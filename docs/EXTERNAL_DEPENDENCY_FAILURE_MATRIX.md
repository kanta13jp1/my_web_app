# 外部依存の一覧と障害影響マトリクス

Issue #6976（親 #6802「外部API/SaaS連携の耐障害・Fail-Openアーキテクチャ設計」）の成果物。対象5サービス（Stripe / Notion / Slack / Discord / FireCrawl）について、依存箇所と障害時の影響を一覧化する。後続の #6977（サービス別フォールバック設計）の入力になる。

調査日: 2026-12-13 / 対象: main ブランチ

## 障害影響マトリクス（要約）

| サービス | 主な依存箇所 | 障害時の影響 | 深刻度 | 既存フォールバック |
|---|---|---|---|---|
| Stripe | schedule-hub / stripe-webhook / shop-checkout ほか、課金画面 | 新規購入・プラン変更が不可。webhook 遅延時は購読状態の反映が遅れる | 高（収益直結） | なし（webhook 再送による回復のみ） |
| Notion | notion_data_source / notion-migration-hub / CI 同期系 | 同期・移行・書き出しジョブの失敗。本体のユーザー機能への影響は限定的 | 低〜中 | 同期ジョブの再実行（正本は Supabase） |
| Slack | core-hub 通知 / 人間承認通知 / CI 通知 | 運用通知・アラートの未達、承認フローの滞留 | 中（障害検知の遅れ） | 一部で Discord と併用可能 |
| Discord | core-hub 通知 / lifestyle-hub / 通知設定画面 | Discord 経由の通知が未達 | 低〜中 | 一部で Slack と代替可能 |
| FireCrawl | 外部URL抽出（firecrawl_v1 モード）/ AI大学更新 CI | 該当モードの抽出ジョブが失敗 | 低 | 標準HTMLパーサー（stdlib_html）へ切替可能 |

## サービス別の詳細

### Stripe

- 依存箇所:
  - Edge Functions: `schedule-hub`（Checkout / Customer Portal / 課金状態、`stripe_account_readiness`）、`stripe-webhook`（webhook 受信と購読状態の反映）、`shop-checkout` / `shop-download` / `shop-funnel`（デジタル商品販売）、`account-lifecycle`（退会時の購読処理）、`growth-hub`
  - クライアント: `lib/services/billing_service.dart`、`lib/pages/subscription_billing_page.dart`、`lib/services/payment_channel_service.dart`、`lib/services/shop_service.dart`
  - CI: `stripe-account-readiness.yml`、`supabase-secrets-validation.yml`、`deploy-prod.yml`
- 障害時の影響:
  - Stripe API 障害: 新規購入・プラン変更・Portal 操作がすべて不可になる。既存の無料機能とコンテンツ閲覧は影響なし。
  - webhook 遅延・欠落: 支払い完了がアプリ側の購読状態に反映されず、支払い済みユーザーが有料機能を使えない時間が生じうる。
- 備考: webhook の冪等化は #6812 で別途対応中。決済の代替手段は存在しないため、Fail-Open の対象は「状態反映の遅延を安全に扱う」ことに限られる。

### Notion

- 依存箇所:
  - Edge Functions: `supabase/functions/_shared/notion_data_source.ts`（共通データソース）、`notion-migration-hub`、`admin-hub`、`growth-hub`、`ai-writing-assistant`
  - クライアント: `lib/services/notion_export_zip_service.dart` ほか書き出し系
  - CI: `notion-sync.yml`、`notion-wbs-cloud-import.yml`、`notion-inventory-cloud-expand.yml`、`notion-migration-cloud-audit.yml` など運用自動化
- 障害時の影響:
  - 同期・移行・WBS 取込ジョブが失敗する（再実行で回復可能）。
  - ユーザー向けには書き出し機能が失敗する程度で、アプリ本体のデータ正本は Supabase のため閲覧・編集は継続できる。
- 備考: 依存は運用・連携系が中心で、コア導線は Notion に依存していない。

### Slack

- 依存箇所:
  - Edge Functions: `core-hub/notification_channels.ts`（通知チャネル基盤）、`_shared/saas_human_approval.ts`（人間承認フローの通知）、`admin-hub`（capacity_report 等）
  - クライアント: `lib/pages/slack_notification_page.dart`（通知設定）
  - CI: `daily-report.yml`、`deploy-prod.yml`、`life-pillars-daily-reminder.yml`、`mcp-audit-anomaly-cron.yml` など多数の通知
- 障害時の影響:
  - 運用通知・アラートが届かず、障害や異常の検知が遅れる（二次被害のリスク）。
  - 人間承認フローの通知が滞ると、承認待ちタスクが滞留する。
  - ユーザー向け機能への直接の影響はない。
- 備考: `notification_channels.ts` は Discord と同じ基盤で扱われており、チャネル単位の代替が可能な箇所がある。

### Discord

- 依存箇所:
  - Edge Functions: `core-hub/notification_channels.ts`、`core-hub/action_registry.ts`、`admin-hub`、`lifestyle-hub`、`_shared/saas_human_approval.ts`
  - クライアント: `lib/pages/discord_notification_page.dart`（通知設定）、`lib/pages/team_chat_page.dart`
- 障害時の影響:
  - Discord 経由の運用通知と、設定済みユーザーへの通知が未達になる。
  - アプリ本体の機能（データの閲覧・編集）への影響はない。
- 備考: Slack と同じ通知基盤のため、影響範囲は「通知チャネル1本の停止」に限定される。

### FireCrawl

- 依存箇所:
  - クライアント: `lib/services/external_markdown_extraction_service.dart`（外部URL抽出の `firecrawl_v1` モード、#2639）
  - CI: `ai-university-update.yml`（コンテンツ取得）
  - Edge Functions からの直接利用はなし（抽出ジョブ経由）
- 障害時の影響:
  - `firecrawl_v1` モードで実行した抽出ジョブが失敗する。AI大学の更新取得も失敗しうる。
- 備考: 抽出モードには標準HTMLパーサー（`stdlib_html`）が組み込み済みで、FireCrawl 障害時はモード切替で代替できる（5サービス中で唯一、実装済みのフォールバックがある）。

## 後続タスクへの接続

- サービス別フォールバック設計（Fail-Open方針）: #6977
- データ整合性保証の設計（リトライ/冪等性）: #6978
- 設計レビューと確定: #6979
- 本マトリクスの要点: Fail-Open 設計が本当に必要なのは Stripe（状態反映の遅延耐性）と通知系（Slack/Discord の相互代替の明示）であり、Notion と FireCrawl は既存の再実行・切替で足りる。
