// 画像生成コスト記録 (#6904 / 親 #6723 画像生成統合: UI統合と利用コスト記録)
//
// media-hub の image.generate 成功時に、既存のコスト記録基盤
// (_shared/ai_call_cost_middleware.ts の recordAiCallCost ->
// ai_call_cost_records テーブル、ai-hub provider.chat_auto と同一経路) へ
// 1 行記録する。新しいテーブルや集計系は作らない。
//
// 規約は既存基盤に従う:
//  - 成功時のみ記録する (呼び出し側が生成成功を確認してから呼ぶ。
//    失敗・フォールバック試行では記録しない)。
//  - フェイルオープン: 記録失敗で生成結果を止めない
//    (recordAiCallCost が例外を吸収し { recorded: false } を返す)。
//  - 価格未登録モデル (dall-e-3 は枚数課金で usage トークンを返さない)
//    は estimated_cost_usd = null / known_pricing = false のまま記録し、
//    0 USD へ暗黙変換しない。

import { extractTokenUsage } from "../_shared/ai_cost_tracker.ts";
import {
  type AiCallCostStore,
  recordAiCallCost,
  type RecordAiCallCostResult,
} from "../_shared/ai_call_cost_middleware.ts";

export interface ImageGenerationCostParams {
  /// 実際に生成に成功したモデル (フォールバック後の確定モデル)。
  model: string;
  /// media-hub の userId。service_role 呼び出しは "service_role" 文字列が
  /// 入るため、uuid 列である ai_call_cost_records.user_id へは null で書く。
  userId: string | null;
  /// OpenAI Images API のレスポンス payload 全体 (usage を抽出する)。
  responsePayload: unknown;
  latencyMs?: number;
  recordedAt?: Date | string;
}

/// image.generate 成功 1 回分の利用量と推定コストを記録する。
export async function recordImageGenerationCost(
  store: AiCallCostStore | null | undefined,
  params: ImageGenerationCostParams,
): Promise<RecordAiCallCostResult> {
  const usage = extractTokenUsage("openai", params.responsePayload);
  return await recordAiCallCost(store, {
    agentName: "media-hub",
    action: "image.generate",
    provider: "openai",
    model: params.model,
    userId: params.userId === "service_role" ? null : params.userId,
    inputTokens: usage.inputUnits,
    outputTokens: usage.outputUnits,
    totalTokens: usage.totalUnits,
    latencyMs: params.latencyMs,
    recordedAt: params.recordedAt,
  });
}
