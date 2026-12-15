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
  const attempted: string[] = [];
  for (let ti = startIndex; ti < ROUTING_TIER_ORDER.length; ti++) {
    const tier = ROUTING_TIER_ORDER[ti];
    const providers = (params.tierProviders[tier] ?? []).filter((pid) =>
      params.isProviderKnown(pid)
    );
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
