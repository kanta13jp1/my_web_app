# AI コスト・サーキットブレーカー 本番運用（#6838）

親 Issue #1380「多層型コスト・サーキットブレーカーの導入」の最終子タスク #6838 の成果物。
実装（#6835 記録 / #6836 4層閾値と自動遮断 / #6837 異常検知アラート）は完了済みであり、
本書は本番適用のための初期閾値・根拠・有効化手順・運用手順を確定する。

## 1. 実装状態（2026-12-19 時点）

| 要素 | 状態 |
|---|---|
| コスト記録（#6835） | `supabase/functions/_shared/ai_call_cost_middleware.ts` の `recordAiCallCost` が ai-hub から呼び出し単位（agent / provider / model / トークン / 推定コスト）で `ai_call_cost_records` へ記録。本番稼働中 |
| 4層サーキットブレーカー（#6836） | PR #7044 で ai-hub `index.ts` に配線済み。プロバイダ呼び出し前に判定し、超過時は HTTP 429（`code: cost_circuit_breaker_tripped`）を返す。**既定は無効**（環境変数で明示的に有効化するまで遮断しない） |
| 異常検知アラート（#6837） | PR #7046 で ai-hub に配線済み。同一エージェントの過去分布から μ + 2σ 以上に逸脱した推定コストを検知し、構造化ログへ出力する（検知のみ・遮断しない）。**既定は無効** |
| 配信 | ai-hub は `.github/workflows/deploy-prod.yml` が main へのマージで本番 Supabase へ配信する |

## 2. 初期閾値と根拠

初期閾値は、コード内既定値（親 #1380 の例示値）をそのまま採用する。
環境変数で上書きしない限り、この値で判定される。

| 層 | 閾値（USD） | 環境変数 | 意味 |
|---|---|---|---|
| 層1 per_request | 2 | `AI_COST_CB_PER_REQUEST_USD` | 1 リクエストの推定コスト上限。登録済み最大単価による保守的な上限見積りで事前判定する |
| 層2 agent_hourly | 10 | `AI_COST_CB_AGENT_HOURLY_USD` | 同一エージェントの直近 1 時間合計 |
| 層3 business_daily | 50 | `AI_COST_CB_BUSINESS_DAILY_USD` | ビジネス全体の当日（UTC）合計 |
| 層4 global_hourly | 100 | `AI_COST_CB_GLOBAL_HOURLY_USD` | プラットフォーム全体の直近 1 時間合計 |

根拠:

- 層1: 通常のチャット呼び出しは、最大単価で見積もっても $2 に達するのは極端なトークン数（長文 × 大きな max_tokens）の場合に限られる。単発の暴走リクエストだけを止め、通常利用には干渉しない水準。
- 層2: 単一エージェントのループ暴走を 1 時間以内に止めるための上限。通常のエージェント利用は無料〜低価格 Tier 中心であり、$10/時間は通常到達しない。
- 層3: 日次予算の最終防衛線。Anthropic / OpenAI の API クレジットを補充しない方針（2026-12-14 オーナー判断）の下では、有料経路の想定日次支出は $50 を大きく下回る。超過は異常事態とみなしてよい。
- 層4: 全体障害・想定外の同時暴走に対する上限。層2・層3 が先に作動する設計であり、層4 は最終的な受け皿。
- いずれの層も、履歴取得に失敗した場合はフェイルオープン（遮断しない）。ただし層1 は履歴を必要としないため、履歴取得失敗時でもブロックする（`ai_call_cost_middleware.ts` の設計どおり）。

## 3. 異常検知アラートの初期設定

- 有効化フラグ: `AI_COST_ANOMALY_ALERT_ENABLED`
- 判定: 同一エージェントの過去コスト分布（平均 μ・標準偏差 σ）に対し、今回の推定コストが μ + 2σ 以上でアラート。最小サンプル数・ベースライン期間はコード内既定値を使う。
- 出力先: ai-hub の構造化ログ（console sink）。遮断はしないため、有効化しても利用者影響はない。

## 4. 有効化手順（本番）

Supabase Edge Function の環境変数（Secrets）を設定する。再デプロイは不要で、設定は後続の呼び出しに反映される。

```bash
# サーキットブレーカー有効化（初期閾値はコード内既定値を採用するため、閾値の環境変数は設定しない）
supabase secrets set AI_COST_CIRCUIT_BREAKER_ENABLED=true --project-ref smmkxxavexumewbfaqpy

# 異常検知アラート有効化
supabase secrets set AI_COST_ANOMALY_ALERT_ENABLED=true --project-ref smmkxxavexumewbfaqpy
```

閾値を変更する場合のみ、該当する閾値環境変数を追加で設定する（正の数値以外は既定値にフォールバックする）。

## 5. 動作確認

1. `ai_call_cost_records` に呼び出し記録が継続して増えていること（記録は有効化前から稼働）。
2. 遮断の確認: 層1 を一時的に極小値（例 `AI_COST_CB_PER_REQUEST_USD=0.000001`）に設定し、ai-hub のチャット呼び出しが HTTP 429 `cost_circuit_breaker_tripped` を返すことを確認後、環境変数を削除して既定値へ戻す。
3. 異常検知の確認: Supabase の Function ログ（ai-hub）にアラートの構造化ログが出力されること。

## 6. 無効化・ロールバック

```bash
supabase secrets set AI_COST_CIRCUIT_BREAKER_ENABLED=false --project-ref smmkxxavexumewbfaqpy
supabase secrets set AI_COST_ANOMALY_ALERT_ENABLED=false --project-ref smmkxxavexumewbfaqpy
# または
supabase secrets unset AI_COST_CIRCUIT_BREAKER_ENABLED AI_COST_ANOMALY_ALERT_ENABLED --project-ref smmkxxavexumewbfaqpy
```

コード側は既定で無効のため、環境変数を外せば即座に有効化前の状態へ戻る。データ（`ai_call_cost_records`）の移行・削除は不要。

## 7. 運用手順

- 有効化フラグ2件（`AI_COST_CIRCUIT_BREAKER_ENABLED` / `AI_COST_ANOMALY_ALERT_ENABLED`）は `supabase/required_secrets.json` に recommended として登録済みであり、supabase-secrets-validation の日次実行で存在を追跡する。未設定のまま日次検証で検出された場合は、本書 §4 の手順で設定する。
- 月次: `get_ai_call_cost_aggregates` でエージェント別・時間帯別の実績を集計し、初期閾値が通常利用に干渉していないか、逆に緩すぎないかを見直す。閾値の変更は環境変数の更新のみで完結し、本書の §2 表をあわせて更新する。
- 遮断が発生した場合: 429 の `blocked_layer` と `observed_usd` / `limit_usd` を確認し、対象エージェントの呼び出し履歴（`ai_call_cost_records`）から暴走か正当な需要増かを切り分ける。正当な需要増であれば閾値を引き上げ、暴走であれば呼び出し側を停止する。
- 関連: モデル別コスト計測とルーティングの本番適用は #6870、`docs/AI_MODEL_ROUTING_POLICY.md` を参照。

## 変更履歴

- 2026-12-19: 初版確定（#6838）。初期閾値 = コード内既定値（親 #1380 例示値）を採用。
