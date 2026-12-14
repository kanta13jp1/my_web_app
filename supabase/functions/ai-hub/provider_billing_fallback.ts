// provider.chat / provider.generate (明示指定) の課金・quota 枯渇時
// フォールバック。
//
// 2026-12-14 オーナー判断で Anthropic / OpenAI のクレジットを補充しない
// ため、明示指定でも枯渇時に限り chat_auto と同じキュレーション済み連鎖
// (QUOTA_FALLBACK_CHAIN: google → nebius → anthropic → openai) を辿り、
// 呼び出し側に paidPlanRequired エラーを返さず応答を返す。
// 候補の選択は provider_payment_cooldown の cooldown / 無効化リストを
// 尊重し、枯渇済みプロバイダへの無駄な再試行を避ける。
// 連鎖が全滅した場合は null を返し、呼び出し側は従来どおり
// paidPlanRequired を返す (fail-closed)。
import {
  QUOTA_FALLBACK_CHAIN,
  selectEligibleProviders,
  type ProviderPaymentCooldownTracker,
} from "./provider_payment_cooldown.ts";

export interface BillingFallbackCallResult {
  ok: boolean;
  text?: string;
  modelUsed?: string;
  error?: string;
}

export interface BillingFallbackSuccess {
  provider: string;
  text: string;
  modelUsed?: string;
  attempted: string[];
}

export async function tryBillingFallback(params: {
  failedProvider: string;
  tracker: ProviderPaymentCooldownTracker;
  disabledRaw?: string | null;
  callProvider: (
    providerId: string,
  ) => Promise<BillingFallbackCallResult>;
  // フォールバック応答文面の受け入れ判定 (例: 出力ガードレール)。
  // 受け入れ時は (マスキング済みの) 返す文面を、拒否時は null を返す。
  // null のプロバイダは不採用として連鎖を続ける。
  acceptText?: (
    providerId: string,
    text: string,
  ) => Promise<string | null> | string | null;
  chain?: readonly string[];
  nowMs?: number;
}): Promise<BillingFallbackSuccess | null> {
  const candidates = selectEligibleProviders(
    params.chain ?? QUOTA_FALLBACK_CHAIN,
    params.tracker,
    params.disabledRaw,
    params.nowMs,
  ).filter((providerId) => providerId !== params.failedProvider);
  const attempted: string[] = [];
  for (const providerId of candidates) {
    attempted.push(providerId);
    let result: BillingFallbackCallResult;
    try {
      result = await params.callProvider(providerId);
    } catch {
      continue;
    }
    if (!result.ok || !result.text) continue;
    let text = result.text;
    if (params.acceptText) {
      const accepted = await params.acceptText(providerId, text);
      if (accepted === null) continue;
      text = accepted;
    }
    return {
      provider: providerId,
      text,
      modelUsed: result.modelUsed,
      attempted,
    };
  }
  return null;
}
