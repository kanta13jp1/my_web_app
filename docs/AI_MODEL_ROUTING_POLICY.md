# AI モデルルーティングポリシー

Issue #6866（親 #6684「最新AIモデルの推論APIハイブリッドルーティング実装」の分割子タスク）の成果物。
ai-hub の推論 API ルーティングについて、モデル選択の基準・コスト上限・障害時のフォールバック順序を確定する。
後続の実装（#6867）・検証（#6868）・コスト計測と本番適用（#6870）は本ポリシーに従う。

## 1. 適用範囲

- 対象: Supabase Edge Function `ai-hub` の `provider.chat`（明示指定）と `provider.chat_auto`（自動ルーティング）。
- 対象外: 画像生成（`media-hub` の `image.generate`）、音声・動画系アクション。これらは各アクションの既存方針に従う。

## 2. 呼び出しモードと基本方針（2026-12-13 オーナー判断）

| モード | 方針 |
|---|---|
| 明示指定 `provider.chat` | **原則 fail-closed**。ただし課金・quota 枯渇（`paidPlanRequired` 検知 / payment cooldown 中）に限り、§5 のキュレーション済み連鎖（Gemini 先頭）へフォールバックして応答を返す（2026-12-14 改定）。それ以外の失敗（認証・入力・通常の API エラー等）では切り替えない。`AI_HUB_BILLING_FALLBACK=off` で従来の完全 fail-closed に戻せる |
| 自動 `provider.chat_auto` | 本ポリシーの Tier 連鎖によるフォールバックを許可する。連鎖は本ポリシーで定義したキュレーション済みの順序のみとし、任意プロバイダへの暗黙の切替はしない |

## 3. Tier 定義（既存実装の確定値）

開始 Tier は原則 free とし、失敗時にのみ上位へエスカレーションする。

| Tier | 代表プロバイダ | 想定コスト / 1K tok |
|---|---|---|
| free | DeepSeek / Groq / Cerebras / SiliconFlow / Novita | $0.0001 |
| budget | SambaNova / Arcee AI / MiniMax / DeepInfra | $0.001 |
| performance | OpenAI / Google / Mistral / Cohere / Perplexity | $0.01 |
| premium | Anthropic Claude / OpenAI GPT-4 系 / Google Gemini Ultra | $0.05 |

出典: 既存実装ドキュメント `docs/blog-drafts/2026-04-18-ai-hub-4tier-auto.md`、プロバイダ全体像は `docs/PROVIDER_CHAT_PROVIDER_MASTER.md`（#6941）。

## 4. 選択基準

1. 既定の開始 Tier は **free**。応答品質が不足する用途（長文生成・高度な推論）は呼び出し側が開始 Tier を performance 以上に明示できる。
2. 同一 Tier 内では、直近の成功率が高いプロバイダを優先する（`ai_hub_chat_logs` の success 実績で判断）。
3. 課金ブロック（`paidPlanRequired` 等）を返したプロバイダは、ai-hub の payment cooldown（15 分）の間、選択候補から除外する。

## 5. フォールバック順序（chat_auto および provider.chat の課金フォールバック）

1. 開始 Tier のプロバイダを順に試行する。
2. Tier 内が全て失敗したら、直上の Tier へエスカレーションし、同様に試行する（free → budget → performance → premium）。
3. 全 Tier が枯渇した場合はエラーを返す（fail-closed）。ポリシー外のプロバイダへの切替は行わない。
4. エスカレーションの契機は API エラー・quota 超過・課金ブロック・タイムアウトとする。正常応答の内容品質では切り替えない。
5. `provider.chat` の課金フォールバック（§2、2026-12-14 改定）は、`QUOTA_FALLBACK_CHAIN`（google → nebius → anthropic → openai）を辿る。payment cooldown 中・無効化リスト掲載中のプロバイダと、失敗した指定プロバイダ自身は候補から除外する。フォールバック応答にも出力ガードレールを適用し、`ai_hub_chat_logs` には実際に応答したプロバイダを記録する。連鎖が全滅した場合は従来どおり `paidPlanRequired` を返す。

## 6. コスト上限

1. 全リクエストについて、推定コストを `ai_hub_chat_logs`（provider / tier / success / model / estimated_cost_usd）に記録する（実装済み）。
2. リクエスト単位の上限は「到達しうる最高 Tier の想定単価 × 入力+出力トークン上限」として機械的に算出される額を超えないことを原則とする。
3. 月次コストの実測集計と上限値の確定・強制（閾値超過時の遮断）は #6870 で行う。本ポリシーでは上限の算出原則のみを確定し、未計測の数値を確定値として扱わない。

## 7. ログと観測

- ルーティングの成否は `ai_hub_chat_logs` で追跡する。
- 課金ブロックはエラーではなく warning として扱い、cooldown で再試行を抑止する（クライアント側の扱いは PR #6999 の方針と整合させる）。

## 8. 後続タスク

| Issue | 内容 | 本ポリシーとの関係 |
|---|---|---|
| #6867 | Edge Function への動的ルーティング実装 | §3–§5 を実装に反映する |
| #6868 | フォールバック動作の検証 | §5 の連鎖を検証する |
| #6870 | モデル別コスト計測と本番適用 | §6-3 の上限確定・強制を行う |

## 9. 変更履歴

- 2026-12-14: 初版確定（#6866）。根拠は既存実装（`provider.chat_auto` の4段階エスカレーション）と 2026-12-13 のオーナー判断（明示指定は fail-closed、自動フォールバックは chat_auto のキュレーション済み連鎖のみ）。
- 2026-12-15: §4-2（Tier 内は直近の成功率が高いプロバイダを優先）を #6867 で実装（`supabase/functions/ai-hub/chat_auto_routing.ts`、直近24時間・最大500件の `ai_hub_chat_logs` から集計、実績なしは中立値 0.5、同率は静的順序を維持）。§4-3 の課金 cooldown / 無効化リストによる候補除外は `callSingleProvider` の既存実装（`shouldSkipProviderForBilling`）で chat_auto でも担保済みであることを確認した。
- 2026-12-14: オーナー判断の改定。Anthropic / OpenAI の API クレジットを補充しない決定に伴い、§2 の `provider.chat` を「課金・quota 枯渇時に限りキュレーション済み連鎖（Gemini 先頭）へフォールバックする」に改める（その他のエラーは従来どおり fail-closed）。あわせて ai-assistant 側にも課金枯渇の cooldown（15 分）と warning 化を導入し、枯渇プロバイダの再試行とエラーログのノイズを抑止する。`AI_HUB_BILLING_FALLBACK=off` / `AI_ASSISTANT_BILLING_COOLDOWN=off` で各々従来動作に戻せる。
