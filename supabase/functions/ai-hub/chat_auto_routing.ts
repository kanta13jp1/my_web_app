// provider.chat_auto の Tier 内プロバイダ順序付け。
//
// docs/AI_MODEL_ROUTING_POLICY.md §4-2: 「同一 Tier 内では、直近の成功率が
// 高いプロバイダを優先する (ai_hub_chat_logs の success 実績で判断)」を
// 実装する (Issue #6867)。従来は TIER_PROVIDERS の静的順序で固定だった。
//
// 設計:
// - 集計対象は直近 24 時間の ai_hub_chat_logs 最大 500 件 (新しい順)。
// - 成功率は success / (success + failure)。実績のないプロバイダは
//   中立値 0.5 として扱い、実測で明確に悪いプロバイダよりは先、
//   実測で良好なプロバイダよりは後に置く。
// - 同率の場合はキュレーション済みの静的順序を維持する (安定ソート)。
// - 統計の取得に失敗した場合は呼び出し側が静的順序へフォールバックする
//   (本モジュールは純関数のみ)。
// なお §4-3 の課金 cooldown / 無効化リストによる候補除外は
// callSingleProvider が shouldSkipProviderForBilling で既に担保している。

export const CHAT_AUTO_STATS_WINDOW_MS = 24 * 60 * 60 * 1000;
export const CHAT_AUTO_STATS_LIMIT = 500;
export const UNMEASURED_PROVIDER_SUCCESS_RATE = 0.5;

export interface ProviderSuccessStat {
  provider: string;
  successCount: number;
  failureCount: number;
}

export interface ChatLogSuccessRow {
  provider?: unknown;
  success?: unknown;
}

export function aggregateProviderSuccessStats(
  rows: readonly ChatLogSuccessRow[],
): Map<string, ProviderSuccessStat> {
  const stats = new Map<string, ProviderSuccessStat>();
  for (const row of rows) {
    if (!row || typeof row !== "object") continue;
    const provider = typeof row.provider === "string"
      ? row.provider.trim().toLowerCase()
      : "";
    // "all" は chat_auto 全滅時の合成行で実プロバイダではないため除外する。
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
