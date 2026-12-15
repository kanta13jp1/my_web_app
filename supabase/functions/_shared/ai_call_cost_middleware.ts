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
