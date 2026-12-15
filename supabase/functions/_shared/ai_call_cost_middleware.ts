// コスト集計ミドルウェア (#6835 / 親 #1380 コスト・サーキットブレーカー分割)
//
// 目的: 各エージェント呼び出し (agent / provider / model / トークン消費 /
// 推定コスト) を呼び出し単位で記録し、エージェント別・時間別に集計できる
// ようにする。閾値判定・自動遮断は後続 Issue (#6836 / #6837) の範囲であり、
// 本ミドルウェアは記録と集計のみを行う (遮断は一切しない)。
//
// 設計方針 (既存 usage_gate.ts / ai_cost_tracker.ts と同じ規約):
//  - フェイルオープン: 記録の失敗で AI 呼び出しを絶対に止めない。
//    recordAiCallCost は例外を投げず、結果を { recorded: false } で返す。
//  - 純粋ロジック (buildAiCallCostRecord / aggregate*) と DB I/O
//    (AiCallCostStore) を分離してテスト容易にする。
//  - 単価・コスト推定は既存 _shared/ai_cost_tracker.ts の
//    estimateModelCostUsd を再利用し、二重定義しない。
//  - オーバーヘッド最小化: 記録は 1 回の insert のみ。ラッパーは成功時に
//    だけ記録し、呼び出し本体の戻り値・例外はそのまま透過する。

import {
  estimateModelCostUsd,
  extractTokenUsage,
  MODEL_PRICING_RATES,
  type SupportedCostProvider,
} from "./ai_cost_tracker.ts";

export const AI_CALL_COST_RECORDS_TABLE = "ai_call_cost_records";

export interface AiCallCostInput {
  /// 呼び出し元エージェント名 (例: "ai-hub", "asset-chat")。
  agentName: string;
  /// 呼び出しアクション名 (例: "provider.chat_auto")。任意。
  action?: string;
  provider: string;
  model: string;
  userId?: string | null;
  inputTokens: number;
  outputTokens: number;
  totalTokens?: number;
  latencyMs?: number;
  recordedAt?: Date | string;
}

/// ai_call_cost_records テーブル 1 行に対応する記録。
export interface AiCallCostRecord {
  agent_name: string;
  action: string;
  provider: SupportedCostProvider;
  model: string;
  user_id: string | null;
  input_tokens: number;
  output_tokens: number;
  total_tokens: number;
  /// 価格未登録モデルでは null (0 へ暗黙変換しない: ai_cost_tracker と同方針)。
  estimated_cost_usd: number | null;
  known_pricing: boolean;
  latency_ms: number;
  recorded_at: string;
}

function nonNegInt(value: number | undefined): number {
  if (typeof value !== "number" || !Number.isFinite(value) || value < 0) {
    return 0;
  }
  return Math.trunc(value);
}

function cleanLabel(value: string | undefined, fallback: string): string {
  const trimmed = (value ?? "").trim().slice(0, 80);
  return trimmed.length > 0 ? trimmed : fallback;
}

function toIso(value: Date | string | undefined): string {
  if (value instanceof Date) return value.toISOString();
  if (typeof value === "string" && value.trim().length > 0) {
    const parsed = new Date(value);
    if (!Number.isNaN(parsed.getTime())) return parsed.toISOString();
  }
  return new Date().toISOString();
}

/// 呼び出し情報からコスト記録を構築する純粋関数 (DB 非依存)。
export function buildAiCallCostRecord(input: AiCallCostInput): AiCallCostRecord {
  const inputTokens = nonNegInt(input.inputTokens);
  const outputTokens = nonNegInt(input.outputTokens);
  const totalTokens = input.totalTokens !== undefined
    ? nonNegInt(input.totalTokens)
    : inputTokens + outputTokens;
  const estimate = estimateModelCostUsd({
    model: input.model,
    provider: input.provider,
    inputUnits: inputTokens,
    outputUnits: outputTokens,
  });
  const userId = (input.userId ?? "").trim();
  return {
    agent_name: cleanLabel(input.agentName, "unknown"),
    action: cleanLabel(input.action, "unknown"),
    provider: estimate.provider,
    model: estimate.model,
    user_id: userId.length > 0 ? userId : null,
    input_tokens: inputTokens,
    output_tokens: outputTokens,
    total_tokens: totalTokens,
    estimated_cost_usd: estimate.estimated_cost_usd,
    known_pricing: estimate.known_pricing,
    latency_ms: nonNegInt(input.latencyMs),
    recorded_at: toIso(input.recordedAt),
  };
}

/// DB I/O 抽象。Supabase に依存せずモック可能にするための注入点。
export interface AiCallCostStore {
  insert(record: AiCallCostRecord): Promise<void>;
}

export interface RecordAiCallCostResult {
  recorded: boolean;
  record: AiCallCostRecord;
  reason?: string;
}

/// 1 回の呼び出しコストを記録する。失敗しても例外を投げない
/// (フェイルオープン: 記録失敗で AI 応答を止めない)。
export async function recordAiCallCost(
  store: AiCallCostStore | null | undefined,
  input: AiCallCostInput,
): Promise<RecordAiCallCostResult> {
  const record = buildAiCallCostRecord(input);
  if (!store) {
    return { recorded: false, record, reason: "missing_store" };
  }
  try {
    await store.insert(record);
    return { recorded: true, record };
  } catch (err) {
    return {
      recorded: false,
      record,
      reason: err instanceof Error ? err.message : String(err),
    };
  }
}

/// Supabase insert の最小構造 (ai_cost_tracker の UsageLogInsertClient と同型)。
export interface AiCallCostInsertClient {
  from(table: string): {
    insert(values: Record<string, unknown>): PromiseLike<{
      error?: { message?: string } | null;
    }>;
  };
}

/// Supabase client を AiCallCostStore に適合させる薄いアダプタ。
export function supabaseAiCallCostStore(
  client: AiCallCostInsertClient,
): AiCallCostStore {
  return {
    async insert(record) {
      const { error } = await client
        .from(AI_CALL_COST_RECORDS_TABLE)
        .insert({ ...record });
      if (error) throw new Error(error.message ?? "insert_failed");
    },
  };
}

export interface AiCallCostUsage {
  inputTokens: number;
  outputTokens: number;
  totalTokens?: number;
}

export interface WithAiCallCostOptions {
  agentName: string;
  action?: string;
  provider: string;
  model: string;
  userId?: string | null;
  /// 結果 payload からトークン使用量を取り出す関数。省略時は
  /// ai_cost_tracker.extractTokenUsage で provider 形式から抽出する。
  extractUsage?: (result: unknown) => AiCallCostUsage;
  now?: Date;
}

/// 呼び出し本体をラップし、成功時にコストを記録するミドルウェア。
/// 本体の戻り値はそのまま返し、本体の例外はそのまま伝播する。
/// 記録の失敗は結果に影響しない (recordAiCallCost が吸収する)。
export async function withAiCallCostRecording<T>(
  store: AiCallCostStore | null | undefined,
  options: WithAiCallCostOptions,
  call: () => Promise<T>,
): Promise<T> {
  const startedAt = performance.now();
  const result = await call();
  const latencyMs = Math.round(performance.now() - startedAt);
  let usage: AiCallCostUsage;
  if (options.extractUsage) {
    usage = options.extractUsage(result);
  } else {
    const extracted = extractTokenUsage(options.provider, result);
    usage = {
      inputTokens: extracted.inputUnits,
      outputTokens: extracted.outputUnits,
      totalTokens: extracted.totalUnits,
    };
  }
  await recordAiCallCost(store, {
    agentName: options.agentName,
    action: options.action,
    provider: options.provider,
    model: options.model,
    userId: options.userId,
    inputTokens: usage.inputTokens,
    outputTokens: usage.outputTokens,
    totalTokens: usage.totalTokens,
    latencyMs,
    recordedAt: options.now,
  });
  return result;
}

export interface AiCallCostAggregate {
  key: string;
  call_count: number;
  input_tokens: number;
  output_tokens: number;
  total_tokens: number;
  /// 価格既知の記録のみの合計 (未知は 0 として加算しない)。
  estimated_cost_usd: number;
}

function emptyAggregate(key: string): AiCallCostAggregate {
  return {
    key,
    call_count: 0,
    input_tokens: 0,
    output_tokens: 0,
    total_tokens: 0,
    estimated_cost_usd: 0,
  };
}

function accumulate(
  map: Map<string, AiCallCostAggregate>,
  key: string,
  record: AiCallCostRecord,
): void {
  const agg = map.get(key) ?? emptyAggregate(key);
  agg.call_count += 1;
  agg.input_tokens += record.input_tokens;
  agg.output_tokens += record.output_tokens;
  agg.total_tokens += record.total_tokens;
  if (record.estimated_cost_usd !== null) {
    agg.estimated_cost_usd = Math.round(
      (agg.estimated_cost_usd + record.estimated_cost_usd) * 1_000_000,
    ) / 1_000_000;
  }
  map.set(key, agg);
}

function sortedAggregates(
  map: Map<string, AiCallCostAggregate>,
): AiCallCostAggregate[] {
  return [...map.values()].sort((a, b) => a.key.localeCompare(b.key));
}

/// エージェント別集計 (SQL 側 get_ai_call_cost_aggregates の 'agent' と同義)。
export function aggregateAiCallCostsByAgent(
  records: readonly AiCallCostRecord[],
): AiCallCostAggregate[] {
  const map = new Map<string, AiCallCostAggregate>();
  for (const record of records) accumulate(map, record.agent_name, record);
  return sortedAggregates(map);
}

export type AiCallCostTimeBucket = "hour" | "day";

/// recorded_at (UTC) から時間バケットキーを作る: hour='YYYY-MM-DDTHH', day='YYYY-MM-DD'。
export function aiCallCostTimeBucketKey(
  recordedAt: string,
  bucket: AiCallCostTimeBucket,
): string {
  const iso = toIso(recordedAt);
  return bucket === "hour" ? iso.slice(0, 13) : iso.slice(0, 10);
}

/// 時間別集計 (SQL 側 get_ai_call_cost_aggregates の 'hour' / 'day' と同義)。
export function aggregateAiCallCostsByTimeBucket(
  records: readonly AiCallCostRecord[],
  bucket: AiCallCostTimeBucket,
): AiCallCostAggregate[] {
  const map = new Map<string, AiCallCostAggregate>();
  for (const record of records) {
    accumulate(map, aiCallCostTimeBucketKey(record.recorded_at, bucket), record);
  }
  return sortedAggregates(map);
}

// ---------------------------------------------------------------------------
// コスト・サーキットブレーカー (#6836 / 親 #1380 分割)
//
// 4 層の閾値でコストを監視し、いずれかを超過したら後続リクエストを
// ブロックする。
//   1. per_request     : 1 リクエストの推定コスト (既定 $2)
//   2. agent_hourly    : 同一エージェントの直近 1 時間合計 (既定 $10)
//   3. business_daily  : ビジネス全体の当日 (UTC) 合計 (既定 $50)
//   4. global_hourly   : プラットフォーム全体の直近 1 時間合計 (既定 $100)
// 「ビジネス」は本アプリ全体の事業スコープを指し、記録に事業 ID 列が
// 無いため当日 (UTC) の全記録合計で判定する。全体 (global) とは
// ウィンドウ (1 日 / 1 時間) と閾値で区別される。
//
// 設計方針:
//  - 判定は履歴 (既に記録されたコスト) に対して行う。閾値を超過した
//    記録が残った時点から、後続リクエストがブロックされる (Issue の
//    「超過時に以降のリクエストを自動ブロック」のとおり)。
//    per_request 層だけは呼び出し側が渡す推定コストで事前判定する。
//  - 価格未登録 (estimated_cost_usd = null) の記録は合計に算入しない
//    (#6835 の集計関数と同じ方針。0 への暗黙変換をしない)。
//  - 履歴取得の失敗では遮断しない (フェイルオープン: usage_gate と
//    同じ規約)。ただし履歴を必要としない per_request 層の超過は、
//    履歴取得に失敗してもブロックする。
//  - 純粋判定 (evaluateAiCostCircuitBreaker) と DB I/O
//    (AiCostCircuitBreakerHistoryStore) を分離してテスト可能にする。
//  - 本番有効化と初期閾値の確定は後続 #6838 の範囲。本モジュールの
//    既定値と環境変数は「設定可能にする」ための仕組みであり、
//    ai-hub 側のゲートは環境変数で明示的に有効化するまで無効。

export interface AiCostCircuitBreakerThresholds {
  /// 層1: 1 リクエストあたりの推定コスト上限 (USD)。
  perRequestUsd: number;
  /// 層2: 同一エージェントの直近 1 時間合計上限 (USD)。
  perAgentHourlyUsd: number;
  /// 層3: ビジネス全体の当日 (UTC) 合計上限 (USD)。
  perBusinessDailyUsd: number;
  /// 層4: プラットフォーム全体の直近 1 時間合計上限 (USD)。
  globalHourlyUsd: number;
}

/// 親 Issue #1380 の例示値を既定閾値とする。
export const DEFAULT_AI_COST_CIRCUIT_BREAKER_THRESHOLDS:
  AiCostCircuitBreakerThresholds = {
    perRequestUsd: 2,
    perAgentHourlyUsd: 10,
    perBusinessDailyUsd: 50,
    globalHourlyUsd: 100,
  };

function positiveUsd(value: number | undefined, fallback: number): number {
  return typeof value === "number" && Number.isFinite(value) && value > 0
    ? value
    : fallback;
}

/// 部分指定された閾値を既定値で補完する。正でない値・非有限値は
/// その層を無効化せず既定値にフォールバックする (誤設定で遮断が
/// 黙って無効になることを防ぐ)。
export function resolveAiCostCircuitBreakerThresholds(
  partial?: Partial<AiCostCircuitBreakerThresholds> | null,
): AiCostCircuitBreakerThresholds {
  const defaults = DEFAULT_AI_COST_CIRCUIT_BREAKER_THRESHOLDS;
  if (!partial) return { ...defaults };
  return {
    perRequestUsd: positiveUsd(partial.perRequestUsd, defaults.perRequestUsd),
    perAgentHourlyUsd: positiveUsd(
      partial.perAgentHourlyUsd,
      defaults.perAgentHourlyUsd,
    ),
    perBusinessDailyUsd: positiveUsd(
      partial.perBusinessDailyUsd,
      defaults.perBusinessDailyUsd,
    ),
    globalHourlyUsd: positiveUsd(
      partial.globalHourlyUsd,
      defaults.globalHourlyUsd,
    ),
  };
}

export interface AiCostCircuitBreakerConfig {
  enabled: boolean;
  thresholds: AiCostCircuitBreakerThresholds;
}

/// 環境変数からサーキットブレーカー設定を読む。
/// - AI_COST_CIRCUIT_BREAKER_ENABLED: "true" / "1" のときだけ有効
///   (既定は無効。本番有効化は #6838 で初期閾値とあわせて行う)。
/// - AI_COST_CB_PER_REQUEST_USD / AI_COST_CB_AGENT_HOURLY_USD /
///   AI_COST_CB_BUSINESS_DAILY_USD / AI_COST_CB_GLOBAL_HOURLY_USD:
///   各層の閾値 (USD)。正の数値でない場合は既定値を使う。
export function loadAiCostCircuitBreakerConfig(
  getEnv: (name: string) => string | undefined,
): AiCostCircuitBreakerConfig {
  const rawEnabled = (getEnv("AI_COST_CIRCUIT_BREAKER_ENABLED") ?? "")
    .trim()
    .toLowerCase();
  const parseThreshold = (name: string): number | undefined => {
    const raw = getEnv(name);
    if (raw === undefined) return undefined;
    const parsed = Number(raw);
    return Number.isFinite(parsed) && parsed > 0 ? parsed : undefined;
  };
  return {
    enabled: rawEnabled === "true" || rawEnabled === "1",
    thresholds: resolveAiCostCircuitBreakerThresholds({
      perRequestUsd: parseThreshold("AI_COST_CB_PER_REQUEST_USD"),
      perAgentHourlyUsd: parseThreshold("AI_COST_CB_AGENT_HOURLY_USD"),
      perBusinessDailyUsd: parseThreshold("AI_COST_CB_BUSINESS_DAILY_USD"),
      globalHourlyUsd: parseThreshold("AI_COST_CB_GLOBAL_HOURLY_USD"),
    }),
  };
}

/// 登録済み単価の最大値で 1 リクエストの推定コスト上限を見積もる。
/// ルーティング前の事前判定で、どのモデルが選ばれても超えない
/// 保守的な上限として使う (入力・出力とも最大単価で計算する)。
export function estimateMaxAiRequestCostUsd(
  inputTokens: number,
  outputTokens: number,
): number {
  let maxInput = 0;
  let maxOutput = 0;
  for (const rate of Object.values(MODEL_PRICING_RATES)) {
    if (rate.inputUsdPer1m > maxInput) maxInput = rate.inputUsdPer1m;
    if (rate.outputUsdPer1m > maxOutput) maxOutput = rate.outputUsdPer1m;
  }
  const input = nonNegInt(inputTokens);
  const output = nonNegInt(outputTokens);
  return Math.round(
    ((input / 1_000_000) * maxInput + (output / 1_000_000) * maxOutput) *
      1_000_000,
  ) / 1_000_000;
}

export type AiCostCircuitBreakerLayer =
  | "per_request"
  | "agent_hourly"
  | "business_daily"
  | "global_hourly";

/// 判定に使う履歴 1 件分 (ai_call_cost_records の必要列のみ)。
/// AiCallCostRecord はそのまま代入できる (構造的型付け)。
export interface AiCostCircuitBreakerHistoryEntry {
  agent_name: string;
  estimated_cost_usd: number | null;
  recorded_at: string;
}

export interface AiCostCircuitBreakerEvaluation {
  allowed: boolean;
  /// ブロックした層。許可時は null。
  blockedLayer: AiCostCircuitBreakerLayer | null;
  /// ブロックした層で観測された合計 (USD)。許可時は 0。
  observedUsd: number;
  /// ブロックした層の閾値 (USD)。許可時は null。
  limitUsd: number | null;
  agentName: string;
  evaluatedAt: string;
}

export interface EvaluateAiCostCircuitBreakerInput {
  agentName?: string;
  /// 既に記録されたコスト履歴 (当日分を含め、判定ウィンドウを
  /// カバーする範囲を渡す)。
  history?: readonly AiCostCircuitBreakerHistoryEntry[];
  /// 今回のリクエストの推定コスト (USD)。null / 未指定の場合は
  /// per_request 層を判定しない (価格不明を 0 とみなさない)。
  estimatedRequestCostUsd?: number | null;
  thresholds?: Partial<AiCostCircuitBreakerThresholds> | null;
  now?: Date | string;
}

function roundUsd(value: number): number {
  return Math.round(value * 1_000_000) / 1_000_000;
}

function historyCostUsd(entry: AiCostCircuitBreakerHistoryEntry): number {
  return typeof entry.estimated_cost_usd === "number" &&
      Number.isFinite(entry.estimated_cost_usd) &&
      entry.estimated_cost_usd > 0
    ? entry.estimated_cost_usd
    : 0;
}

/// 4 層閾値の純粋判定 (DB 非依存)。層は per_request →
/// agent_hourly → business_daily → global_hourly の順に評価し、
/// 最初に超過した層でブロックする。超過は「閾値より大きい」
/// (ちょうど閾値と同額は許可)。
export function evaluateAiCostCircuitBreaker(
  input: EvaluateAiCostCircuitBreakerInput,
): AiCostCircuitBreakerEvaluation {
  const thresholds = resolveAiCostCircuitBreakerThresholds(input.thresholds);
  const nowIso = toIso(input.now);
  const nowMs = new Date(nowIso).getTime();
  const agentName = cleanLabel(input.agentName, "unknown");
  const base = { agentName, evaluatedAt: nowIso };

  // 層1: リクエスト単位
  const requestCost = input.estimatedRequestCostUsd;
  if (
    typeof requestCost === "number" && Number.isFinite(requestCost) &&
    requestCost > thresholds.perRequestUsd
  ) {
    return {
      ...base,
      allowed: false,
      blockedLayer: "per_request",
      observedUsd: roundUsd(requestCost),
      limitUsd: thresholds.perRequestUsd,
    };
  }

  const hourStartMs = nowMs - 3_600_000;
  const dayKey = nowIso.slice(0, 10);
  let agentHourlyUsd = 0;
  let businessDailyUsd = 0;
  let globalHourlyUsd = 0;
  for (const entry of input.history ?? []) {
    const recordedMs = new Date(entry.recorded_at).getTime();
    if (!Number.isFinite(recordedMs) || recordedMs > nowMs) continue;
    const cost = historyCostUsd(entry);
    if (cost === 0) continue;
    if (recordedMs > hourStartMs) {
      globalHourlyUsd += cost;
      if (entry.agent_name === agentName) agentHourlyUsd += cost;
    }
    if (toIso(entry.recorded_at).slice(0, 10) === dayKey) {
      businessDailyUsd += cost;
    }
  }

  // 層2: エージェント 1 時間
  if (agentHourlyUsd > thresholds.perAgentHourlyUsd) {
    return {
      ...base,
      allowed: false,
      blockedLayer: "agent_hourly",
      observedUsd: roundUsd(agentHourlyUsd),
      limitUsd: thresholds.perAgentHourlyUsd,
    };
  }
  // 層3: ビジネス 1 日
  if (businessDailyUsd > thresholds.perBusinessDailyUsd) {
    return {
      ...base,
      allowed: false,
      blockedLayer: "business_daily",
      observedUsd: roundUsd(businessDailyUsd),
      limitUsd: thresholds.perBusinessDailyUsd,
    };
  }
  // 層4: 全体 1 時間
  if (globalHourlyUsd > thresholds.globalHourlyUsd) {
    return {
      ...base,
      allowed: false,
      blockedLayer: "global_hourly",
      observedUsd: roundUsd(globalHourlyUsd),
      limitUsd: thresholds.globalHourlyUsd,
    };
  }
  return {
    ...base,
    allowed: true,
    blockedLayer: null,
    observedUsd: 0,
    limitUsd: null,
  };
}

/// 履歴取得の DB I/O 抽象。Supabase に依存せずモック可能にする。
export interface AiCostCircuitBreakerHistoryStore {
  /// sinceIso 以降に記録されたコスト履歴を返す。
  listCostsSince(sinceIso: string): Promise<AiCostCircuitBreakerHistoryEntry[]>;
}

/// Supabase select チェーンの最小構造。
export interface AiCostCircuitBreakerHistoryQueryClient {
  from(table: string): {
    select(columns: string): {
      gte(
        column: string,
        value: string,
      ): PromiseLike<{
        data: unknown;
        error?: { message?: string } | null;
      }>;
    };
  };
}

/// Supabase client を履歴ストアに適合させる薄いアダプタ。
export function supabaseAiCostCircuitBreakerHistoryStore(
  client: AiCostCircuitBreakerHistoryQueryClient,
): AiCostCircuitBreakerHistoryStore {
  return {
    async listCostsSince(sinceIso) {
      const { data, error } = await client
        .from(AI_CALL_COST_RECORDS_TABLE)
        .select("agent_name, estimated_cost_usd, recorded_at")
        .gte("recorded_at", sinceIso);
      if (error) throw new Error(error.message ?? "history_query_failed");
      if (!Array.isArray(data)) return [];
      const entries: AiCostCircuitBreakerHistoryEntry[] = [];
      for (const row of data) {
        if (!row || typeof row !== "object") continue;
        const record = row as Record<string, unknown>;
        if (
          typeof record.agent_name !== "string" ||
          typeof record.recorded_at !== "string"
        ) continue;
        entries.push({
          agent_name: record.agent_name,
          estimated_cost_usd: typeof record.estimated_cost_usd === "number"
            ? record.estimated_cost_usd
            : null,
          recorded_at: record.recorded_at,
        });
      }
      return entries;
    },
  };
}

export interface CheckAiCostCircuitBreakerResult
  extends AiCostCircuitBreakerEvaluation {
  /// 履歴を取得して判定できたか。false のときは履歴層を判定できて
  /// いない (フェイルオープンで許可、または per_request 層のみで
  /// ブロック)。理由は reason に入る。
  checked: boolean;
  reason?: string;
}

/// 履歴を取得して 4 層判定を行う。履歴取得の失敗では例外を投げず、
/// 履歴層はフェイルオープン (許可) とし、per_request 層の超過だけは
/// 履歴なしでもブロックする。
export async function checkAiCostCircuitBreaker(
  store: AiCostCircuitBreakerHistoryStore | null | undefined,
  input: EvaluateAiCostCircuitBreakerInput,
): Promise<CheckAiCostCircuitBreakerResult> {
  const nowIso = toIso(input.now);
  if (!store) {
    const evaluation = evaluateAiCostCircuitBreaker({
      ...input,
      history: [],
      now: nowIso,
    });
    return { ...evaluation, checked: false, reason: "missing_store" };
  }
  try {
    // business_daily 層が当日 (UTC) 全体を必要とするため、当日
    // 0 時以降の履歴を取得する (hourly 層のウィンドウも含む)。
    const dayStartIso = `${nowIso.slice(0, 10)}T00:00:00.000Z`;
    // 日付境界をまたぐ直近 1 時間は前日分も必要になるため、取得範囲は
    // 「当日 0 時」と「現在 - 1 時間」の早い方からとする。
    const hourStartIso = new Date(new Date(nowIso).getTime() - 3_600_000)
      .toISOString();
    const sinceIso = dayStartIso < hourStartIso ? dayStartIso : hourStartIso;
    const history = await store.listCostsSince(sinceIso);
    const evaluation = evaluateAiCostCircuitBreaker({
      ...input,
      history,
      now: nowIso,
    });
    return { ...evaluation, checked: true };
  } catch (err) {
    const evaluation = evaluateAiCostCircuitBreaker({
      ...input,
      history: [],
      now: nowIso,
    });
    return {
      ...evaluation,
      checked: false,
      reason: err instanceof Error ? err.message : String(err),
    };
  }
}

// ---------------------------------------------------------------------------
// コスト異常検知アラート (#6837 / 親 #1380 分割)
//
// 同一エージェントの過去コスト分布 (平均 μ・標準偏差 σ) から、対象
// コストが μ + 2σ 以上に逸脱していたらアラートを出力する。
// #6836 のサーキットブレーカー (閾値超過で遮断) とは独立した検知
// 専用の仕組みで、こちらは遮断しない (検知とアラート出力のみ)。
//
// 設計方針:
//  - ベースラインは同一エージェントの価格既知の記録のみで作る
//    (価格未登録 null は算入しない。#6835 / #6836 と同じ方針)。
//  - 標準偏差は母標準偏差 (population) を使う。逸脱は
//    「対象コスト - μ >= kσ」(k の既定は 2、Issue の 2σ 逸脱)。
//    σ = 0 (ベースラインが全て同額) のときは、平均を超えた対象を
//    逸脱として扱う (z スコア無限大相当で、zScore は null を返す)。
//  - ベースライン件数が minSamples (既定 5) 未満では判定しない
//    (reason: "insufficient_samples")。統計が安定しないうちは
//    誤アラートを出さない。
//  - アラート出力・履歴取得の失敗では例外を投げない
//    (フェイルオープン)。検知は呼び出しを止めない。
//  - 純粋判定 (evaluateAiCostAnomaly) と I/O (履歴ストアは
//    #6836 のものを再利用 + アラート sink) を分離してテスト可能に
//    する。
//  - 既定は無効。AI_COST_ANOMALY_ALERT_ENABLED=true/1 で有効化
//    する。本番有効化は後続 #6838 の範囲。

export interface AiCostAnomalyConfig {
  /// 逸脱とみなす σ の倍数 (既定 2 = Issue の 2σ)。
  sigmaMultiplier: number;
  /// 判定に必要なベースラインの最小件数 (既定 5)。
  minSamples: number;
  /// ベースラインとして遡る時間 (時間単位、既定 24)。
  baselineWindowHours: number;
}

export const DEFAULT_AI_COST_ANOMALY_CONFIG: AiCostAnomalyConfig = {
  sigmaMultiplier: 2,
  minSamples: 5,
  baselineWindowHours: 24,
};

function positiveInt(value: number | undefined, fallback: number): number {
  return typeof value === "number" && Number.isFinite(value) && value >= 1
    ? Math.trunc(value)
    : fallback;
}

/// 部分指定された異常検知設定を既定値で補完する。正でない値・
/// 非有限値は既定値にフォールバックする (誤設定で検知が黙って
/// 無効・過敏になることを防ぐ)。
export function resolveAiCostAnomalyConfig(
  partial?: Partial<AiCostAnomalyConfig> | null,
): AiCostAnomalyConfig {
  const defaults = DEFAULT_AI_COST_ANOMALY_CONFIG;
  if (!partial) return { ...defaults };
  return {
    sigmaMultiplier: positiveUsd(
      partial.sigmaMultiplier,
      defaults.sigmaMultiplier,
    ),
    minSamples: positiveInt(partial.minSamples, defaults.minSamples),
    baselineWindowHours: positiveUsd(
      partial.baselineWindowHours,
      defaults.baselineWindowHours,
    ),
  };
}

export interface AiCostAnomalyAlertConfig {
  enabled: boolean;
  anomaly: AiCostAnomalyConfig;
}

/// 環境変数から異常検知アラート設定を読む。
/// - AI_COST_ANOMALY_ALERT_ENABLED: "true" / "1" のときだけ有効
///   (既定は無効。本番有効化は #6838 で行う)。
/// - AI_COST_ANOMALY_SIGMA / AI_COST_ANOMALY_MIN_SAMPLES /
///   AI_COST_ANOMALY_BASELINE_HOURS: 検知パラメータ。正の数値で
///   ない場合は既定値を使う。
export function loadAiCostAnomalyAlertConfig(
  getEnv: (name: string) => string | undefined,
): AiCostAnomalyAlertConfig {
  const rawEnabled = (getEnv("AI_COST_ANOMALY_ALERT_ENABLED") ?? "")
    .trim()
    .toLowerCase();
  const parsePositive = (name: string): number | undefined => {
    const raw = getEnv(name);
    if (raw === undefined) return undefined;
    const parsed = Number(raw);
    return Number.isFinite(parsed) && parsed > 0 ? parsed : undefined;
  };
  return {
    enabled: rawEnabled === "true" || rawEnabled === "1",
    anomaly: resolveAiCostAnomalyConfig({
      sigmaMultiplier: parsePositive("AI_COST_ANOMALY_SIGMA"),
      minSamples: parsePositive("AI_COST_ANOMALY_MIN_SAMPLES"),
      baselineWindowHours: parsePositive("AI_COST_ANOMALY_BASELINE_HOURS"),
    }),
  };
}

export interface AiCostStatistics {
  count: number;
  meanUsd: number;
  /// 母標準偏差 (population standard deviation)。
  stdDevUsd: number;
}

/// コスト列の平均と母標準偏差を計算する純粋関数。
export function computeAiCostStatistics(
  values: readonly number[],
): AiCostStatistics {
  const valid = values.filter((v) =>
    typeof v === "number" && Number.isFinite(v) && v >= 0
  );
  if (valid.length === 0) return { count: 0, meanUsd: 0, stdDevUsd: 0 };
  const mean = valid.reduce((a, b) => a + b, 0) / valid.length;
  const variance = valid.reduce((a, b) => a + (b - mean) ** 2, 0) /
    valid.length;
  return {
    count: valid.length,
    meanUsd: roundUsd(mean),
    stdDevUsd: roundUsd(Math.sqrt(variance)),
  };
}

export interface AiCostAnomalyEvaluation {
  /// 2σ 以上の逸脱を検知したか。
  anomaly: boolean;
  agentName: string;
  /// 判定対象のコスト (USD)。未指定・不正値のときは null。
  observedUsd: number | null;
  /// ベースラインの平均 μ (USD)。
  meanUsd: number;
  /// ベースラインの標準偏差 σ (USD)。
  stdDevUsd: number;
  /// 逸脱の境界 μ + kσ (USD)。
  thresholdUsd: number;
  /// (対象 - μ) / σ。σ = 0 のときは null。
  zScore: number | null;
  /// ベースラインに使った件数。
  sampleCount: number;
  evaluatedAt: string;
  /// 判定しなかった理由 ("insufficient_samples" / "missing_cost")。
  reason?: string;
}

export interface EvaluateAiCostAnomalyInput {
  agentName?: string;
  /// 過去コスト履歴。ベースラインはこのうち同一エージェントの
  /// 価格既知の記録だけで作る (AiCallCostRecord をそのまま渡せる)。
  history?: readonly AiCostCircuitBreakerHistoryEntry[];
  /// 判定対象のコスト (USD)。null / 未指定の場合は判定しない
  /// (価格不明を 0 とみなさない)。
  candidateCostUsd?: number | null;
  sigmaMultiplier?: number;
  minSamples?: number;
  /// checkAiCostAnomaly が履歴取得範囲を決めるために使う。
  /// evaluateAiCostAnomaly 自体は履歴を絞り込まない。
  baselineWindowHours?: number;
  now?: Date | string;
}

function baselineCostUsd(
  entry: AiCostCircuitBreakerHistoryEntry,
): number | null {
  return typeof entry.estimated_cost_usd === "number" &&
      Number.isFinite(entry.estimated_cost_usd) &&
      entry.estimated_cost_usd >= 0
    ? entry.estimated_cost_usd
    : null;
}

/// 2σ 逸脱の純粋判定 (DB 非依存)。同一エージェントの履歴から
/// ベースライン統計を作り、対象コストと比較する。
export function evaluateAiCostAnomaly(
  input: EvaluateAiCostAnomalyInput,
): AiCostAnomalyEvaluation {
  const config = resolveAiCostAnomalyConfig({
    sigmaMultiplier: input.sigmaMultiplier,
    minSamples: input.minSamples,
    baselineWindowHours: input.baselineWindowHours,
  });
  const nowIso = toIso(input.now);
  const nowMs = new Date(nowIso).getTime();
  const agentName = cleanLabel(input.agentName, "unknown");

  const baseline: number[] = [];
  for (const entry of input.history ?? []) {
    if (entry.agent_name !== agentName) continue;
    const recordedMs = new Date(entry.recorded_at).getTime();
    if (!Number.isFinite(recordedMs) || recordedMs > nowMs) continue;
    const cost = baselineCostUsd(entry);
    if (cost === null) continue;
    baseline.push(cost);
  }
  const stats = computeAiCostStatistics(baseline);
  const thresholdUsd = roundUsd(
    stats.meanUsd + config.sigmaMultiplier * stats.stdDevUsd,
  );
  const base = {
    agentName,
    meanUsd: stats.meanUsd,
    stdDevUsd: stats.stdDevUsd,
    thresholdUsd,
    sampleCount: stats.count,
    evaluatedAt: nowIso,
  };

  const candidate = input.candidateCostUsd;
  if (
    typeof candidate !== "number" || !Number.isFinite(candidate) ||
    candidate < 0
  ) {
    return {
      ...base,
      anomaly: false,
      observedUsd: null,
      zScore: null,
      reason: "missing_cost",
    };
  }
  if (stats.count < config.minSamples) {
    return {
      ...base,
      anomaly: false,
      observedUsd: roundUsd(candidate),
      zScore: null,
      reason: "insufficient_samples",
    };
  }
  const zScore = stats.stdDevUsd > 0
    ? Math.round(((candidate - stats.meanUsd) / stats.stdDevUsd) * 1_000_000) /
      1_000_000
    : null;
  const anomaly = stats.stdDevUsd > 0
    ? roundUsd(candidate - stats.meanUsd) >=
      roundUsd(config.sigmaMultiplier * stats.stdDevUsd) && candidate > stats.meanUsd
    : candidate > stats.meanUsd;
  return {
    ...base,
    anomaly,
    observedUsd: roundUsd(candidate),
    zScore,
  };
}

/// アラート 1 件分。構造化ログとして出力され、監視側で拾える。
export interface AiCostAnomalyAlert {
  type: "ai_cost_anomaly_alert";
  agentName: string;
  observedUsd: number;
  meanUsd: number;
  stdDevUsd: number;
  thresholdUsd: number;
  zScore: number | null;
  sampleCount: number;
  detectedAt: string;
}

/// 判定結果が異常のときだけアラートを構築する。
export function buildAiCostAnomalyAlert(
  evaluation: AiCostAnomalyEvaluation,
): AiCostAnomalyAlert | null {
  if (!evaluation.anomaly || evaluation.observedUsd === null) return null;
  return {
    type: "ai_cost_anomaly_alert",
    agentName: evaluation.agentName,
    observedUsd: evaluation.observedUsd,
    meanUsd: evaluation.meanUsd,
    stdDevUsd: evaluation.stdDevUsd,
    thresholdUsd: evaluation.thresholdUsd,
    zScore: evaluation.zScore,
    sampleCount: evaluation.sampleCount,
    detectedAt: evaluation.evaluatedAt,
  };
}

/// アラート出力先の抽象。テストではモックを注入できる。
export type AiCostAnomalyAlertSink = (
  alert: AiCostAnomalyAlert,
) => void | Promise<void>;

/// 既定のアラート出力: 構造化ログを console.warn に出す
/// (Edge Function のログ収集で拾える形式)。
export const consoleAiCostAnomalyAlertSink: AiCostAnomalyAlertSink = (
  alert,
) => {
  console.warn(`[ai-cost-anomaly] ${JSON.stringify(alert)}`);
};

export interface CheckAiCostAnomalyResult extends AiCostAnomalyEvaluation {
  /// 履歴を取得して判定できたか。false のときは履歴が無く
  /// 判定できていない (理由は reason に入る)。
  checked: boolean;
  /// アラートが sink へ正常に出力されたか。
  alerted: boolean;
  /// 検知したアラート (異常でないときは null)。
  alert: AiCostAnomalyAlert | null;
}

/// 履歴を取得して 2σ 判定を行い、異常ならアラートを出力する。
/// 履歴取得・アラート出力の失敗では例外を投げない
/// (フェイルオープン: 検知の失敗で呼び出しを止めない)。
export async function checkAiCostAnomaly(
  store: AiCostCircuitBreakerHistoryStore | null | undefined,
  input: EvaluateAiCostAnomalyInput,
  sink?: AiCostAnomalyAlertSink,
): Promise<CheckAiCostAnomalyResult> {
  const nowIso = toIso(input.now);
  const emit = async (
    evaluation: AiCostAnomalyEvaluation,
    checked: boolean,
    reason?: string,
  ): Promise<CheckAiCostAnomalyResult> => {
    const alert = buildAiCostAnomalyAlert(evaluation);
    if (!alert) {
      return { ...evaluation, checked, reason, alerted: false, alert: null };
    }
    try {
      await (sink ?? consoleAiCostAnomalyAlertSink)(alert);
      return { ...evaluation, checked, reason, alerted: true, alert };
    } catch {
      return { ...evaluation, checked, reason, alerted: false, alert };
    }
  };

  if (!store) {
    const evaluation = evaluateAiCostAnomaly({
      ...input,
      history: [],
      now: nowIso,
    });
    return emit(
      { ...evaluation, reason: "missing_store" },
      false,
      "missing_store",
    );
  }
  try {
    const config = resolveAiCostAnomalyConfig({
      sigmaMultiplier: input.sigmaMultiplier,
      minSamples: input.minSamples,
      baselineWindowHours: input.baselineWindowHours,
    });
    const sinceIso = new Date(
      new Date(nowIso).getTime() - config.baselineWindowHours * 3_600_000,
    ).toISOString();
    const history = await store.listCostsSince(sinceIso);
    const evaluation = evaluateAiCostAnomaly({ ...input, history, now: nowIso });
    return emit(evaluation, true);
  } catch (err) {
    const evaluation = evaluateAiCostAnomaly({
      ...input,
      history: [],
      now: nowIso,
    });
    const reason = err instanceof Error ? err.message : String(err);
    return emit({ ...evaluation, reason }, false, reason);
  }
}

// ---------------------------------------------------------------------------
// コスト集計の読み出し口 (#7042 / #6835 後続、#7041 の cost_summary 契約)
//
// ai-hub の `ai_hub.cost_summary` アクションが返す集計サマリを、
// #6835 の ai_call_cost_records とその集計規約の上に構築する純関数群。
// 契約 (#7041 の実装を正とする):
//  - 入力: days (任意、既定 30、1〜90 にクランプ) と granularity
//    (任意、既定 "day"、"hour" | "day")。
//  - 出力バケット: { key, calls, success_calls, failure_calls,
//    input_tokens, output_tokens, estimated_cost_usd,
//    cost_recorded_calls }。by_action / by_provider はコスト降順、
//    by_time は時系列順で、バケットキーは UTC バケット開始時刻の
//    ISO 文字列。
//  - コスト未記録 (estimated_cost_usd が null) の呼び出しは金額 0 として
//    合算しつつ、cost_recorded_calls で記録カバレッジを可視化する
//    (#6835 の集計と同じく、未知コストを合計へ算入しない)。
//
// success / failure について: ai_call_cost_records は #6835 の記録経路
// (withAiCallCostRecording / provider.chat_auto の成功後記録) が
// 「完了した呼び出し」だけを書き込むため、記録 1 件 = 成功した呼び出し
// であり、失敗した呼び出しはそもそも記録されない。よって
// success_calls は calls と一致し、failure_calls は常に 0 になる
// (記録側の挙動は本読み出し口では変更しない)。

export interface AiCallCostSummaryBucket {
  /** action 名 / provider 名 / 時刻バケット (ISO) / "total" のいずれか。 */
  key: string;
  calls: number;
  success_calls: number;
  failure_calls: number;
  input_tokens: number;
  output_tokens: number;
  /** estimated_cost_usd の合計 (未記録は 0 として合算)。 */
  estimated_cost_usd: number;
  /** コストが記録されていた呼び出し数 (カバレッジ把握用)。 */
  cost_recorded_calls: number;
}

export interface AiCallCostSummary {
  totals: AiCallCostSummaryBucket;
  by_action: AiCallCostSummaryBucket[];
  by_provider: AiCallCostSummaryBucket[];
  by_time: AiCallCostSummaryBucket[];
}

export interface AiCallCostSummaryQuery {
  days: number;
  granularity: AiCallCostTimeBucket;
}

/// cost_summary の入力 (days / granularity) を契約どおりに解決する。
/// days は既定 30、1〜90 にクランプし、有限でない値は既定に倒す。
/// granularity は "hour" のときだけ hour、それ以外は "day"。
export function resolveAiCallCostSummaryQuery(input: {
  days?: unknown;
  granularity?: unknown;
}): AiCallCostSummaryQuery {
  const daysRaw = Number(input.days ?? 30);
  const days = Number.isFinite(daysRaw)
    ? Math.min(Math.max(Math.trunc(daysRaw), 1), 90)
    : 30;
  return {
    days,
    granularity: input.granularity === "hour" ? "hour" : "day",
  };
}

function emptySummaryBucket(key: string): AiCallCostSummaryBucket {
  return {
    key,
    calls: 0,
    success_calls: 0,
    failure_calls: 0,
    input_tokens: 0,
    output_tokens: 0,
    estimated_cost_usd: 0,
    cost_recorded_calls: 0,
  };
}

function accumulateSummary(
  map: Map<string, AiCallCostSummaryBucket>,
  key: string,
  record: AiCallCostRecord,
): void {
  const bucket = map.get(key) ?? emptySummaryBucket(key);
  addToSummaryBucket(bucket, record);
  map.set(key, bucket);
}

function addToSummaryBucket(
  bucket: AiCallCostSummaryBucket,
  record: AiCallCostRecord,
): void {
  bucket.calls += 1;
  // 記録されるのは完了した呼び出しのみ (冒頭コメント参照)。
  bucket.success_calls += 1;
  bucket.input_tokens += record.input_tokens;
  bucket.output_tokens += record.output_tokens;
  if (record.estimated_cost_usd !== null) {
    bucket.estimated_cost_usd = Math.round(
      (bucket.estimated_cost_usd + record.estimated_cost_usd) * 1_000_000,
    ) / 1_000_000;
    bucket.cost_recorded_calls += 1;
  }
}

/// aiCallCostTimeBucketKey ('YYYY-MM-DDTHH' / 'YYYY-MM-DD') を
/// バケット開始時刻の ISO 文字列へ展開する。
function summaryTimeBucketKey(
  recordedAt: string,
  granularity: AiCallCostTimeBucket,
): string {
  const key = aiCallCostTimeBucketKey(recordedAt, granularity);
  return granularity === "hour" ? `${key}:00:00.000Z` : `${key}T00:00:00.000Z`;
}

function sortedSummaryBuckets(
  map: Map<string, AiCallCostSummaryBucket>,
): AiCallCostSummaryBucket[] {
  return [...map.values()].sort((a, b) =>
    b.estimated_cost_usd - a.estimated_cost_usd || b.calls - a.calls ||
    a.key.localeCompare(b.key)
  );
}

/// ai_call_cost_records の記録を action 別・provider 別・時間別に集計し、
/// ai_hub.cost_summary の契約形式 (totals / by_action / by_provider /
/// by_time) で返す。集計対象の取得 (期間・上限 5,000 件) は呼び出し側
/// (アクション) の責務で、本関数は渡された記録だけを集計する。
export function summarizeAiCallCosts(
  records: readonly AiCallCostRecord[],
  granularity: AiCallCostTimeBucket = "day",
): AiCallCostSummary {
  const totals = emptySummaryBucket("total");
  const byAction = new Map<string, AiCallCostSummaryBucket>();
  const byProvider = new Map<string, AiCallCostSummaryBucket>();
  const byTime = new Map<string, AiCallCostSummaryBucket>();

  for (const record of records) {
    addToSummaryBucket(totals, record);
    accumulateSummary(byAction, record.action, record);
    accumulateSummary(byProvider, record.provider, record);
    accumulateSummary(
      byTime,
      summaryTimeBucketKey(record.recorded_at, granularity),
      record,
    );
  }

  return {
    totals,
    by_action: sortedSummaryBuckets(byAction),
    by_provider: sortedSummaryBuckets(byProvider),
    // 時間バケットはコスト順ではなく時系列順に返す。
    by_time: [...byTime.values()].sort((a, b) => a.key.localeCompare(b.key)),
  };
}
