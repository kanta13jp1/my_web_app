# サービス別フォールバック設計（Fail-Open 方針）

Issue #6977（親 #6802「外部API/SaaS連携の耐障害・Fail-Openアーキテクチャ設計」）の成果物。外部依存マトリクス（`docs/EXTERNAL_DEPENDENCY_FAILURE_MATRIX.md`、#6976）を入力に、サービスごとに障害時のフォールバック挙動を設計する。データ整合性（リトライ/冪等性）は `docs/FAIL_OPEN_DATA_CONSISTENCY_DESIGN.md`（#6978）で扱う。

調査日: 2026-12-13 / 対象: main ブランチ

## 設計原則

1. **読み取りは開き、書き込みと課金は閉じる。** 外部障害時に継続してよいのは、既に手元（Supabase / 端末キャッシュ）にあるデータの閲覧まで。新規の課金・契約変更・外部への書き込みは安全側に倒し、失敗を明示する。
2. **障害を隠さない。** フォールバック中は UI / ログに「外部サービス障害のため代替動作中」であることを残す。無言で古いデータを最新のように見せない。
3. **正本は Supabase。** 外部サービスは連携先であって正本ではない（Notion 連携はこの原則が既に成立している。他サービスも同じ前提で設計する）。
4. **フォールバックは恒常化させない。** 復旧検知後は通常経路へ自動で戻り、フォールバック期間中の差分は整合性設計（#6978）の手順で解消する。

## Stripe（深刻度: 高）

依存箇所: `schedule-hub`（Checkout / Customer Portal / 課金状態）、`stripe-webhook`（購読状態の反映）、`shop-checkout` / `shop-download` / `shop-funnel`、`account-lifecycle`、クライアントの `billing_service.dart` ほか。

| 状況 | 設計 |
|---|---|
| Stripe API 障害（新規購入・プラン変更・Portal） | Fail-Closed。購入導線は「決済サービス障害のため受付停止中」を表示して中断する。代替決済は用意しない（二重課金・状態不整合の温床になるため）。既存ユーザーのコンテンツ閲覧・無料機能は影響を受けないので通常どおり継続する。 |
| webhook 遅延・欠落（支払い済みなのに未反映） | Fail-Open（読み取り側）。購読状態は最後に確認できた状態を「確認中」として表示し、有料機能の利用は直近の確定状態に基づいて継続可能とする。ただし状態の確定表示（請求書・領収書・プラン確定画面）は webhook 反映まで確定扱いにしない。復旧は webhook 再送 + 定期リコンサイル（schedule-hub の課金状態取得で突合）で行う。冪等性は #6812 の webhook 冪等化が前提。 |
| 障害検知 | Checkout / Portal のエラー率と webhook 受信遅延を監視し、閾値超過で運用通知（Slack/Discord）へ送る。 |

ポイント: Stripe で Fail-Open にできるのは「状態反映の遅延を安全に扱う」範囲のみで、決済そのものは開かない。これはマトリクス（#6976）の結論と一致する。

## Notion（深刻度: 低〜中）

依存箇所: `_shared/notion_data_source.ts`、`notion-migration-hub`、`admin-hub`、`growth-hub`、`ai-writing-assistant`、書き出し系クライアント、CI 同期系。

| 状況 | 設計 |
|---|---|
| Notion API 障害 | Fail-Open。同期・移行・WBS 取込ジョブは失敗させて再実行キューに残す（データ正本は Supabase のため、アプリ本体の閲覧・編集は継続可能）。書き出し機能は失敗を明示し、再実行導線を出す。 |
| 復旧時 | ジョブの再実行で回復する。差分は Supabase 側を正として再同期し、Notion 側の古い内容で上書きしない。 |

新規の仕組みは不要で、既存の「再実行で回復」を正式なフォールバックとして位置づける。

## Slack（深刻度: 中）

依存箇所: `core-hub/notification_channels.ts`、`_shared/saas_human_approval.ts`（人間承認通知）、`admin-hub`、CI 通知多数、通知設定画面。

| 状況 | 設計 |
|---|---|
| Slack 障害（運用通知） | Fail-Open（チャネル代替）。`notification_channels.ts` の基盤で Discord と相互代替可能な設計とし、Slack 送信失敗時は同一内容を Discord へ送る。両方落ちた場合は通知をキューに保持し、復旧後に遅延送信する（アラートの欠落を防ぐ）。 |
| Slack 障害（人間承認フロー） | Fail-Open（導線代替）。通知が届かなくても承認が止まらないよう、承認待ちはアプリ内（管理画面）からも確認・承認できる状態を正とし、Slack は通知チャネルの一つと位置づける。承認そのものの記録は Supabase 側に残るため、通知欠落で承認記録は失われない。 |

## Discord（深刻度: 低〜中）

依存箇所: `core-hub/notification_channels.ts`、`action_registry.ts`、`lifestyle-hub`、`_shared/saas_human_approval.ts`、通知設定画面、`team_chat_page.dart`。

| 状況 | 設計 |
|---|---|
| Discord 障害 | Fail-Open（チャネル代替）。Slack と同じ通知基盤のため、影響は「通知チャネル 1 本の停止」に限定される。運用通知は Slack へ代替送信し、ユーザー向け通知は次回送信機会にまとめ送りする。アプリ本体機能（データの閲覧・編集）は無影響のため通常継続する。 |

Slack / Discord は片系障害では相互代替、両系障害ではキュー保持という二段構えにする。

## FireCrawl（深刻度: 低）

依存箇所: `external_markdown_extraction_service.dart` の `firecrawl_v1` モード、CI の `ai-university-update.yml`。

| 状況 | 設計 |
|---|---|
| FireCrawl 障害 | Fail-Open（モード切替）。抽出は標準 HTML パーサー（`stdlib_html`）へ自動で降格させる（実装済みの唯一のフォールバック。これを正式仕様として明記する）。降格時は抽出品質が下がりうることをジョブ結果に記録し、FireCrawl 復旧後は通常モードへ戻す。AI大学の更新取得も同じ降格を適用し、取得失敗で更新全体を止めない。 |

## まとめ

| サービス | Fail-Open の範囲 | Fail-Closed の範囲 | 主な新規実装 |
|---|---|---|---|
| Stripe | 購読状態の読み取り（確認中表示つき） | 新規購入・プラン変更・Portal | webhook 遅延の突合リコンサイル、障害表示 |
| Notion | 同期・書き出しの遅延実行 | なし（正本は Supabase） | なし（既存再実行の正式化） |
| Slack | Discord への代替送信、承認のアプリ内導線 | なし | チャネル代替とキュー保持 |
| Discord | Slack への代替送信 | なし | チャネル代替（Slack と共通） |
| FireCrawl | `stdlib_html` への自動降格 | なし | なし（実装済みの正式化） |

## 後続タスクへの接続

- データ整合性保証の設計（リトライ/冪等性）: #6978
- 設計レビューと確定: #6979
- 本設計の実装は本 Issue の範囲外（設計の確定まで）。実装に進む場合はサービス単位で別 Issue を切ること。
