# 本番インフラヘルス監視: 項目と閾値の定義

Issue #6949（親 #6765「本番インフラヘルス監視と自動ロールバック・保守体制AIシミュレーション」の分割子タスク）の成果物。
監視対象（エラーログ・トラフィック・インフラ指標）とアラート閾値を定義する。監視の実装とアラート通知は #6950、自動ロールバックのシミュレーションは #6951、閾値アラートへの自動対応シミュレーションの検証は #6952 で行う。

## 1. 既存の監視基盤（現状）

| 基盤 | 内容 | 出力 |
|---|---|---|
| `.github/workflows/health-monitor.yml` | 2 時間毎（cron `3 */2 * * *`）に Firebase Hosting と主要 Edge Function、サポートチケット取得を確認 | `docs/health-status.json` / `docs/infra-status.json` |
| Sentry | クライアント/サーバのエラーログ収集（#6779 系で整備中） | Sentry プロジェクト |
| GitHub Actions | deploy-prod / CI の失敗がそのまま障害シグナルになる | Actions 実行結果 |
| 外部依存 | Stripe / Notion / Slack / Discord / FireCrawl の障害影響は `docs/EXTERNAL_DEPENDENCY_FAILURE_MATRIX.md`（#6976）で整理済み | 同文書 |

## 2. 監視項目と閾値

到達性は「連続失敗回数」で機械的に判定する（health-monitor は 2 時間周期のため、2 回連続失敗 = 約 4 時間の継続障害）。

| # | 項目 | 測定方法 | 正常 | 警告（warning） | 重大（critical） |
|---|---|---|---|---|---|
| H1 | サイト到達性（Firebase Hosting） | health-monitor の firebase チェック（HTTP ステータス） | 200 | 1 回失敗 | 2 回連続失敗 |
| H2 | 主要 Edge Function 稼働 | health-monitor の infra チェック（get-home-dashboard / guitar-recording-studio / health-check 等の ok） | 全て ok | いずれか 1 件が 1 回失敗 | いずれかが 2 回連続失敗、または同時 2 件以上の失敗 |
| H3 | Supabase 到達性 | `docs/infra-status.json` の `supabase.all_ok` | true | 1 回 false | 2 回連続 false |
| H4 | サポートチケット取得経路 | admin-hub `support.list` の HTTP ステータス | 200 | 1 回非 200 | 2 回連続非 200 |
| H5 | エラーログ急増（Sentry） | 新規 issue 数と error イベント数の前日同時刻比 | 平常範囲 | 前日比 2 倍以上 | 前日比 5 倍以上、または新規 fatal の発生 |
| H6 | デプロイ健全性 | deploy-prod の直近実行結果 | success | — | 直近の本番デプロイが failure |
| H7 | 外部依存の障害 | #6976 マトリクスの各サービス状態 | 全て正常 | 1 サービス障害（フォールバックで継続可能） | フォールバック不能なサービス（Stripe 等）の障害 |

注記:
- H5 の倍率は相対閾値として本ポリシーで確定する。絶対件数の初期値は、#6950 の実装時に直近 14 日の実績分布から置く（未計測の数値を確定値として扱わない）。
- H7 の「継続可能か」は #6976 マトリクスの深刻度と #6977 のフォールバック設計に従う。

## 3. アラート時の対応（定義）

| レベル | 対応 |
|---|---|
| warning | 次回の定期確認まで様子見し、継続する場合は記録を残す。自動対応はしない |
| critical | オーナーへ通知する。自動ロールバックは行わない（ロールバックは #6951 のシミュレーションで安全性を検証してから判断する） |

## 4. 後続タスク

| Issue | 内容 | 本定義との関係 |
|---|---|---|
| #6950 | 監視の実装とアラート通知 | §2 の項目・閾値を health-monitor 等へ実装する |
| #6951 | 自動ロールバックのシミュレーション実施 | §3 の critical 対応の前提検証 |
| #6952 | 閾値アラートへの自動対応シミュレーションの検証 | §2–§3 の運用検証 |

## 5. 実装（#6950）

- 評価器: `scripts/health_alerts.py`（単体テスト `scripts/health_alerts_test.py`、PR #7040）。health-monitor がコミットする `docs/health-status.json` / `docs/infra-status.json` の現行値と前回値（git 履歴）から連続失敗回数を数え、§2 の閾値で H1〜H4 を warning / critical 判定する。H5〜H7 は呼び出し側が extras（Sentry 前日比 / deploy-prod 直近結果 / 外部依存状態）を渡した場合のみ判定し、未提供なら unknown（未計測を異常扱いしない。§2 注記に従い、未計測の数値を確定値として扱わない）。
- 実行: `.github/workflows/health-alerts.yml`（本 PR #7038、フォローアップ #7036 を兼ねる）が health-monitor の後に 2 時間毎（cron `38 */2 * * *`）に評価する。H6 の extras は同ワークフローが deploy-prod の直近実行結果を取得して渡す。
- 通知経路: §3 の通り critical のみオーナーへ通知する。経路はリポジトリ既存のアラート方式（config-size-monitor / schedule-resilience-watch と同じ GitHub Issue 起票）に統一し、同タイトルの open Issue がある場合は新規起票せずコメントで更新する。warning は Job Summary / artifact への記録のみ（自動対応なし）。自動ロールバックは行わない。
- 検証: `workflow_dispatch` の `simulate=true` で異常スナップショット（H1・H2 の 2 回連続失敗）を評価器へ入力すると、`[SIMULATION]` と明記したアラート Issue が起票され、実経路でアラートが飛ぶことを確認できる。シミュレーション入力に対する評価器の応答は `scripts/health_alerts_simulation_test.py` でも検証する。

## 6. 自動ロールバックのシミュレーション（#6951）

§3 の判断前提として、自動ロールバックの手順をシミュレーションで再現し、前状態へ戻せることを確認した（#6951 の受け入れ条件）。本番には一切触れていない。

- ハーネス: `scripts/rollback_simulation.py`。サンドボックス（一時ディレクトリ配下のみ許可し、リポジトリツリー内はガードで拒否）で、実ロールバックと同じ並びを再現する: (1) 前状態スナップショットの取得、(2) 障害のある新リリースのデプロイ模擬、(3) 評価器（`scripts/health_alerts.py`）による critical 検知（deploy-prod failure の extras を含む）、(4) バックアップからの復元（障害リリースが追加したファイルも除去）、(5) 復元後のマニフェスト（ファイル集合 + SHA-256）が前状態と完全一致することと、評価器が overall=ok / alert=False に戻ることの検証。
- 結果: 復元は完全一致（restored=true）を確認。障害状態は評価器が critical / alert=True と検知し、ロールバック後に正常系へ戻った。レポートは `[SIMULATION]` と明記され、simulation=True を含む。
- テスト: `scripts/rollback_simulation_test.py`（4 件）を専用 CI `.github/workflows/rollback-simulation-test.yml` で実行する。同ワークフローの手動実行ではハーネス自体も走らせ、レポートを Job Summary に残す。
- 実ロールバックの判断: 本シミュレーションは手順の安全性（前状態への復元可能性）の検証であり、本番の自動ロールバックは引き続き行わない（§3）。実障害時にロールバックする場合はオーナー判断で、main への revert コミット → deploy-prod による再デプロイ（前状態の再配信）を手動手順とする。

## 7. 閾値アラートへの自動対応シミュレーション（#6952）

§2–§3 の運用検証として、#6950 の評価器が上げ得る閾値アラート（H1〜H7 の critical と warning）に対し、「自動対応を有効化したら何が起きるか」を判断シミュレーションで検証し、結果と課題を記録した（#6952 の受け入れ条件）。本番には一切触れておらず、自動対応は有効化していない。出力は would-*（実行したつもり）の判断記録のみである。

- ハーネス: `scripts/auto_response_simulation.py`。評価器（`scripts/health_alerts.py`）に項目別の障害スナップショットを実際に渡して critical を発生させ、その判断に対して would-be 自動対応の候補（H1/H6=would-revert、H2/H4=would-restart、H5=would-scale、H3/H7=would-notify）を、ガードレール付きの判断エンジンで評価する。ガードレール（シミュレーション用の想定値）: 確認再評価（対応直前に再評価しても critical の場合だけ進む）、クールダウン 1800 秒、実行回数上限 3 回/3600 秒、フラップ減衰（7200 秒以内に 5 回発火したら通知のみへエスカレーション）、デプロイウィンドウ中の凍結、オーナー承認ゲート（would-revert / would-scale は承認必須）。
- 項目別マトリクス（単発 critical への判断）: H1 → would-revert は承認ゲートで停止（would_request_approval）、H2 → would-restart を実行可（would_execute）、H3 → notify_only、H4 → would-restart を実行可、H5 → would-scale は承認ゲートで停止、H6 → would-revert は承認ゲートで停止、H7 → notify_only。warning（H2 で検証）は §3 の通り record_only（自動対応なし）。
- シナリオ結果（判断 26 件、うち would_execute 8 件、不安全な実行 0 件、承認ゲートの迂回 0 件）:
  - 単発アラート（H2 critical 持続）: would-restart が全ガードレールを通過して would_execute。正しく安全と評価。
  - アラートストーム（全項目同時 critical + 再発）: 判断 9 件。would_execute 3 件で上限に達し、再発した H4 は suppressed_max_actions。承認必須 3 件（H1/H5/H6）は全て承認ゲートで停止、H3/H7 は notify_only。
  - フラッピング（H2 が 4000 秒以内に 5 回発火）: would_execute 2 件に抑えられ、クールダウン抑制 2 件、5 回目で escalated_notify_only（通知のみへ切替）。
  - 誤検知（critical 直後の再評価で回復）: 確認再評価が効き suppressed_unconfirmed。対応していたら不要な再起動になっていた。
  - デプロイウィンドウ中の critical（H6 + H2）: 両方とも suppressed_deploy_window で凍結され、would_execute は 0 件。
- テスト: `scripts/auto_response_simulation_test.py`（10 件）を専用 CI `.github/workflows/auto-response-simulation-test.yml` で実行する（#6951 の rollback-simulation-test と同型）。同ワークフローの手動実行ではハーネス自体も走らせ、レポートを Job Summary に残す。
- 課題（シミュレーションで確認した所見）:
  - F1（high）: would-revert / would-scale は承認ゲートで常に自動実行できない。#6951 の判断（ロールバックはオーナーが手動で判断する）と整合するが、自動対応の実効範囲は再起動系（H2/H4）と通知に限られる。承認フローを設計しない限り、これ以上の自動化は進められない。
  - F2（high）: 評価器にはフラップ減衰がなく、自動対応側で必須になる。到達性判定は連続失敗回数だけであり、クールダウンとフラップ減衰がなければフラッピング時に再起動が連発することを確認した。
  - F3（medium）: アラートストームでは上限が安全側に効くが、根本原因の相関がない。H6（デプロイ失敗）が根本原因で他項目が派生しているような相関は評価器も対応側も持たず、優先順位付けは人間判断が残る。
  - F4（medium）: 誤検知への即時対応は不要な再起動を招くため、確認再評価が必須。単発の瞬断やスナップショットの古さに反応しないよう、対応前の再評価は自動対応の前提条件になる。
  - F5（medium）: H3 / H7 は外部依存のため自動対応の射程外。Supabase と外部依存先はこちらから復旧操作できず通知のみが正しい対応であり、自動対応の対象は自前の配信物・関数に限られることを運用定義として明示する必要がある。
  - F6（low）: デプロイウィンドウの凍結は安全だが初動遅延とトレードオフ。デプロイ起因の障害（H6）への初動も遅れるため、凍結の解除条件（デプロイ完了直後の再評価）を運用に組み込む必要がある。
  - F7（low）: H5 の would-scale は原因がコード起因なら無効。エラー急増への増強は容量起因の場合に限られ、原因切り分けなしの自動増強は行うべきでない（承認必須とした理由）。
- 結論: ガードレールの下では自動対応は安全側に倒れることを確認したが、本シミュレーションをもって自動対応は有効化しない。§3 の方針（critical はオーナー通知、自動ロールバックは行わない）を維持する。

## 8. 変更履歴

- 2026-12-16: 閾値アラートへの自動対応シミュレーションを #6952 で実施（`scripts/auto_response_simulation.py`、テスト `scripts/auto_response_simulation_test.py`、CI `.github/workflows/auto-response-simulation-test.yml`）。判断 26 件で不安全な実行 0 件・承認ゲート迂回 0 件を確認し、結果と課題 F1〜F7 を §7 に記録した。自動対応は有効化していない。
- 2026-12-16: 自動ロールバックのシミュレーションを #6951 で実施（`scripts/rollback_simulation.py`、テスト `scripts/rollback_simulation_test.py`、CI `.github/workflows/rollback-simulation-test.yml`）。前状態への完全復元を確認し、§6 を追加した。本番の自動ロールバックは引き続き行わない。
- 2026-12-15: H1〜H7 の閾値評価とアラート判定を #6950 で実装（`scripts/health_alerts.py`、テスト `scripts/health_alerts_test.py`）。H1〜H4 は health-status.json / infra-status.json の現在・前回スナップショットで判定し、H5〜H7 は呼び出し側が extras（Sentry 前日比 / deploy-prod 直近結果 / 外部依存状態）を渡した場合に判定する。定期実行と critical 時の Issue 通知は #7038 の `.github/workflows/health-alerts.yml` で完結した。
- 2026-12-14: 初版確定（#6949）。既存の health-monitor（2 時間周期・到達性チェック）と #6976 の障害影響マトリクスを前提に、項目と閾値を定義した。
- 2026-12-15: `.github/workflows/health-alerts.yml` を追加（#7038、フォローアップ #7036 を兼ねる）。定期評価・critical 時の Issue 通知・simulate 検証経路を実装し、§5 を最終構成に合わせて更新した。
