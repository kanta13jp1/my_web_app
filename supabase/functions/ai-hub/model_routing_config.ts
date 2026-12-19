// Issue #6867: ai-hub の設定駆動ダイナミックルーティング。
//
// docs/AI_MODEL_ROUTING_POLICY.md §3–§5 (Tier 定義 / 選択基準 /
// フォールバック順序) を、ハードコード済みの既定値の上から環境変数
// AI_HUB_ROUTING_CONFIG (JSON) で上書きできるようにする。設定を変える
// だけでプロバイダ/モデルが切り替わり、コード変更・再デプロイなしに
// ルーティングを調整できる。
//
// 設定が未指定・不正な場合は空の設定として扱い、既定値と完全に同一の
// 挙動になる (fail-safe)。明示指定 provider.chat の fail-closed 方針と
// 課金フォールバック (provider_billing_fallback.ts / QUOTA_FALLBACK_CHAIN)
// には一切干渉しない。
//
// Issue #7034: ポリシー §4-2「同一 Tier 内では直近の成功率が高い
// プロバイダを優先する」を runTierRouting に統合した。設定の tiers は
// 候補集合 (と同率時の順序) として尊重し、成功率統計が渡された場合に
// のみ Tier 内順序を成功率降順に組み替える。統計が無い・取得できない
// 場合は従来順序 (設定 → 既定) にフォールバックする。
//
// 設定フォーマット:
// {
//   "default_tier": "performance",
//   "tiers": { "free": ["groq", "deepseek"], "premium": ["anthropic"] },
//   "provider_models": { "google": "gemini-3.1-pro", "openai": "gpt-6.1" }
// }
// - default_tier: リクエストが tier を指定しない場合の開始 Tier。
//   省略時は従来どおり effort からの決定に従う。
// - tiers: Tier ごとの試行順プロバイダ列。空配列・不正な Tier は無視し、
//   その Tier は既定値を使う。未知のプロバイダ ID は呼び出し側の
//   isProviderKnown で除外される。
// - provider_models: プロバイダごとの使用モデル上書き。リクエストで
//   明示されたモデルが最優先で、次に本設定、最後にプロバイダ既定値。

export type RoutingTier = "free" | "budget" | "performance" | "premium";

export const ROUTING_TIER_ORDER: readonly RoutingTier[] = [
  "free",
  "budget",
  "performance",
  "premium",
];

export interface ModelRoutingConfig {
  defaultTier?: RoutingTier;
  tierProviders: Partial<Record<RoutingTier, string[]>>;
  providerModels: Record<string, string>;
}

export function emptyModelRoutingConfig(): ModelRoutingConfig {
  return { tierProviders: {}, providerModels: {} };
}

function normalizeTier(value: unknown): RoutingTier | undefined {
  if (typeof value !== "string") return undefined;
  const raw = value.trim().toLowerCase();
  return (ROUTING_TIER_ORDER as readonly string[]).includes(raw)
    ? (raw as RoutingTier)
    : undefined;
}

function normalizeProviderId(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const id = value.trim().toLowerCase();
  return id.length > 0 ? id : null;
}

function normalizeProviderList(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  const seen = new Set<string>();
  const providers: string[] = [];
  for (const item of value) {
    const id = normalizeProviderId(item);
    if (id && !seen.has(id)) {
      seen.add(id);
      providers.push(id);
    }
  }
  return providers;
}

export function parseModelRoutingConfig(
  raw?: string | null,
): ModelRoutingConfig {
  const config = emptyModelRoutingConfig();
  if (!raw || !raw.trim()) return config;
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return config;
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return config;
  }
  const record = parsed as Record<string, unknown>;

  const defaultTier = normalizeTier(record.default_tier ?? record.defaultTier);
  if (defaultTier) config.defaultTier = defaultTier;

  const tiers = record.tiers;
  if (tiers && typeof tiers === "object" && !Array.isArray(tiers)) {
    for (const [key, value] of Object.entries(tiers)) {
      const tier = normalizeTier(key);
      if (!tier) continue;
      const providers = normalizeProviderList(value);
      if (providers.length > 0) config.tierProviders[tier] = providers;
    }
  }

  const models = record.provider_models ?? record.providerModels;
  if (models && typeof models === "object" && !Array.isArray(models)) {
    for (const [key, value] of Object.entries(models)) {
      const providerId = normalizeProviderId(key);
      if (!providerId || typeof value !== "string") continue;
      const model = value.trim();
      if (model.length > 0) config.providerModels[providerId] = model;
    }
  }

  return config;
}

// Tier ごとの実効プロバイダ列を返す。設定がある Tier は設定が優先し、
// それ以外は既定値 (ポリシー §3 の確定値) を使う。
export function resolveTierProviders(
  config: ModelRoutingConfig,
  defaults: Record<RoutingTier, readonly string[]>,
): Record<RoutingTier, string[]> {
  const resolved = {} as Record<RoutingTier, string[]>;
  for (const tier of ROUTING_TIER_ORDER) {
    const configured = config.tierProviders[tier];
    resolved[tier] = configured && configured.length > 0
      ? [...configured]
      : [...(defaults[tier] ?? [])];
  }
  return resolved;
}

// 開始 Tier の決定 (ポリシー §4-1)。リクエスト明示が最優先、次に設定の
// default_tier、最後に effort 由来の Tier。設定が無ければ従来どおり
// 「明示 ?? effort」になる。
export function resolveStartTier(
  config: ModelRoutingConfig,
  requestedTier: RoutingTier | undefined,
  effortTier: RoutingTier,
): RoutingTier {
  return requestedTier ?? config.defaultTier ?? effortTier;
}

// モデル選択の優先順位: リクエスト明示 > 設定 provider_models >
// anthropic の effort ルート > undefined (プロバイダ既定値)。
export function resolveProviderModel(params: {
  config: ModelRoutingConfig;
  providerId: string;
  explicitModel?: string;
  anthropicModel?: string;
}): string | undefined {
  if (params.explicitModel) return params.explicitModel;
  const configured = params.config.providerModels[
    params.providerId.trim().toLowerCase()
  ];
  if (configured) return configured;
  if (params.providerId === "anthropic") return params.anthropicModel;
  return undefined;
}

// ポリシー §4-2「同一 Tier 内では直近の成功率が高いプロバイダを優先する」
// のための統計。集計対象は直近 24 時間の ai_hub_chat_logs 最大 500 件。
// 成功率 = success / (success + failure)。実績のないプロバイダは中立値
// 0.5 として扱い、測定済みで確実に悪いプロバイダより先、測定済みで
// 良好なプロバイダより後に置く。同率の場合は入力順 (設定 → 既定の
// 静的順序) を維持する安定ソートにする。
export const SUCCESS_RATE_STATS_WINDOW_MS = 24 * 60 * 60 * 1000;
export const SUCCESS_RATE_STATS_LIMIT = 500;
export const UNMEASURED_PROVIDER_SUCCESS_RATE = 0.5;

export interface ProviderSuccessStat {
  provider: string;
  successCount: number;
  failureCount: number;
}

export interface ProviderSuccessLogRow {
  provider?: unknown;
  success?: unknown;
}

// ai_hub_chat_logs の行から provider 別の成功/失敗件数を集計する。
// 合成行 "all" (chat_auto 全滅時の記録) と型の合わない行は除外する。
export function aggregateProviderSuccessStats(
  rows: readonly ProviderSuccessLogRow[],
): Map<string, ProviderSuccessStat> {
  const stats = new Map<string, ProviderSuccessStat>();
  for (const row of rows) {
    if (!row || typeof row !== "object") continue;
    const provider = typeof row.provider === "string"
      ? row.provider.trim().toLowerCase()
      : "";
    if (!provider || provider === "all") continue;
    if (typeof row.success !== "boolean") continue;
    const stat = stats.get(provider) ??
      { provider, successCount: 0, failureCount: 0 };
    if (row.success) {
      stat.successCount += 1;
    } else {
      stat.failureCount += 1;
    }
    stats.set(provider, stat);
  }
  return stats;
}

export function providerSuccessRate(
  stat: ProviderSuccessStat | undefined,
): number {
  if (!stat) return UNMEASURED_PROVIDER_SUCCESS_RATE;
  const total = stat.successCount + stat.failureCount;
  if (total <= 0) return UNMEASURED_PROVIDER_SUCCESS_RATE;
  return stat.successCount / total;
}

// Tier 内の候補順を成功率降順に組み替える。候補集合そのものは変えない
// (設定の tiers / 既定値は候補集合と同率時の順序として尊重する)。
export function orderProvidersBySuccessRate(
  providers: readonly string[],
  stats: ReadonlyMap<string, ProviderSuccessStat>,
): string[] {
  return providers
    .map((provider, index) => ({
      provider,
      index,
      rate: providerSuccessRate(stats.get(provider.trim().toLowerCase())),
    }))
    .sort((a, b) => (b.rate - a.rate) || (a.index - b.index))
    .map((entry) => entry.provider);
}

export interface RoutedProviderCallResult {
  ok: boolean;
  text?: string;
  modelUsed?: string;
  inputTokens?: number;
  outputTokens?: number;
  error?: string;
}

export interface RoutedProviderSuccess {
  provider: string;
  tier: RoutingTier;
  text: string;
  modelUsed?: string;
  inputTokens?: number;
  outputTokens?: number;
  attempted: string[];
}

// ポリシー §5 の Tier エスカレーション (開始 Tier → 上位 Tier の順に
// 試行し、全滅したら null = fail-closed) を実行する。プロバイダ呼び出し
// 自体は callProvider に委譲するため、呼び出し側の時間予算・ログ・
// 課金 cooldown (callSingleProvider 内蔵) などの既存挙動と合成できる。
export async function runTierRouting(params: {
  config: ModelRoutingConfig;
  tierProviders: Record<RoutingTier, readonly string[]>;
  startTier: RoutingTier;
  isProviderKnown: (providerId: string) => boolean;
  callProvider: (
    providerId: string,
    model: string | undefined,
  ) => Promise<RoutedProviderCallResult>;
  explicitModel?: string;
  anthropicModel?: string;
  // ポリシー §4-2: 直近の成功率統計。渡された場合は各 Tier 内の試行順を
  // 成功率降順に組み替える (候補集合は tierProviders のまま変えない)。
  // 未指定・空の場合は従来順序 (設定 → 既定) のままになる。
  providerSuccessStats?: ReadonlyMap<string, ProviderSuccessStat>;
  // 統計を遅延取得する場合の取得関数。runTierRouting が開始時に一度だけ
  // 呼び、失敗 (例外 / null / undefined) した場合は従来順序に
  // フォールバックする (best-effort)。
  fetchProviderSuccessStats?: () => Promise<
    ReadonlyMap<string, ProviderSuccessStat> | null | undefined
  >;
  // false を返すと試行を打ち切る (例: リクエスト全体の時間予算切れ)。
  beforeAttempt?: (providerId: string, tier: RoutingTier) => boolean;
  onAttemptFailed?: (
    providerId: string,
    tier: RoutingTier,
    result: RoutedProviderCallResult,
    attemptMs: number,
  ) => void;
}): Promise<RoutedProviderSuccess | null> {
  const startIndex = ROUTING_TIER_ORDER.indexOf(params.startTier);
  if (startIndex === -1) return null;
  let successStats = params.providerSuccessStats;
  if (!successStats && params.fetchProviderSuccessStats) {
    try {
      successStats = (await params.fetchProviderSuccessStats()) ?? undefined;
    } catch {
      successStats = undefined;
    }
  }
  const attempted: string[] = [];
  for (let ti = startIndex; ti < ROUTING_TIER_ORDER.length; ti++) {
    const tier = ROUTING_TIER_ORDER[ti];
    const knownProviders = (params.tierProviders[tier] ?? []).filter((pid) =>
      params.isProviderKnown(pid)
    );
    const providers = successStats
      ? orderProvidersBySuccessRate(knownProviders, successStats)
      : knownProviders;
    for (const providerId of providers) {
      if (params.beforeAttempt && !params.beforeAttempt(providerId, tier)) {
        return null;
      }
      attempted.push(providerId);
      const attemptStartedAt = performance.now();
      let result: RoutedProviderCallResult;
      try {
        result = await params.callProvider(
          providerId,
          resolveProviderModel({
            config: params.config,
            providerId,
            explicitModel: params.explicitModel,
            anthropicModel: params.anthropicModel,
          }),
        );
      } catch (e) {
        result = { ok: false, error: String(e) };
      }
      if (result.ok && result.text) {
        return {
          provider: providerId,
          tier,
          text: result.text,
          modelUsed: result.modelUsed,
          inputTokens: result.inputTokens,
          outputTokens: result.outputTokens,
          attempted,
        };
      }
      params.onAttemptFailed?.(
        providerId,
        tier,
        result,
        Math.round(performance.now() - attemptStartedAt),
      );
    }
  }
  return null;
}
