# Critical Journey 一覧

Issue #6857（親 #6671「E2E/結合テストカバレッジ整備」）の成果物。主要導線（critical journey）を一覧化し、優先度と既存テストカバレッジの対応を確定する。後続の #6858（工程別テストコマンドマップ）と #6859（CI証跡ノート）の入力になる。

調査日: 2026-12-13 / 対象: main ブランチ

## 優先度の定義

- **P0**: 収益・認証・中核価値に直結し、壊れると即座にユーザー影響が出る導線
- **P1**: 主要機能の導線。壊れると機能単位で利用不可になる
- **P2**: 付加価値・実験系の導線。既存の個別 spec でカバーされているものを含む

## 既存テスト資産（棚卸し時点）

- Playwright（`test/e2e/`）: spec 31 本。ただし大半はラボ/ゲーム系ページ（sea-shelter 群、lumen-path、neon-showcase 等）とランディング系で、中核導線の認証付き E2E は存在しない
- 公開 smoke（`test/e2e/public_smoke.spec.ts`）: `/`、`/project-gantt`、`/referral` のシェル返却のみ
- ビジュアルリグレッション（`test/e2e/visual_regression.spec.ts`）: ランディング、プライバシー、利用規約のスナップショット
- Flutter integration_test: `payslip_review_test.dart`、`real_world_danshari_integration_test.dart`、資産負債の読み取り契約サポート
- Dart E2E（`test/e2e/*_test.dart`）: `workbook_evidence_flow_test.dart`、`waste_observation_test.dart`、`python_block_review_scenarios_test.dart`
- CI: `e2e-smoke.yml`（公開 smoke + visual evidence + jwenv）、`minimal-e2e-gate.yml`

## Journey 一覧

### P0

| ID | Journey | 導線（route） | 既存カバレッジ | ギャップ |
|---|---|---|---|---|
| J01 | 訪問→登録→ログイン→ホーム | `/` → `/login` → `/home` | 公開 smoke（シェルのみ）、landing 系 spec | 認証付きフロー全体が未整備（#6938 の対象） |
| J02 | 資産管理: 残高・負債の閲覧と記録 | `/asset-management` | integration_test の読み取り契約、workbook_evidence_flow | 書き込み系の E2E が薄い |
| J03 | 課金: プラン購入→購読状態の反映 | `/subscription-billing` → Stripe Checkout → webhook 反映 | paddle_sandbox_checkout.spec.ts（Paddle の sandbox のみ） | Stripe 本経路の E2E がない |
| J04 | AI大学: コンテンツ学習と provider.chat | `/ai-university` → `/ai-university-content` | なし | E2E 未整備 |
| J05 | 給与明細レビュー | 資産管理内の給与明細フロー | integration_test/payslip_review_test.dart | fixture ベースのみ |

### P1

| ID | Journey | 導線（route） | 既存カバレッジ | ギャップ |
|---|---|---|---|---|
| J06 | ブログ閲覧 | `/blog` → `/blog/post` | なし | E2E 未整備 |
| J07 | ノート作成・編集 | `/note-list` | なし | E2E 未整備 |
| J08 | プロジェクト管理（ガント） | `/project-gantt`、`/gantt-timeline` | 公開 smoke（シェルのみ） | 操作系の E2E がない |
| J09 | 地方選挙データ閲覧 | `/local-election-700` | なし | E2E 未整備 |
| J10 | AI 文章アシスタント | `/ai-writing-assistant` | なし（EF 側の Deno テストのみ） | 画面導線の E2E がない |
| J11 | 設定変更とアカウント削除 | `/settings` → `/account-deletion` | なし | E2E 未整備 |
| J12 | リファラル | `/referral` | 公開 smoke（シェルのみ） | 導線の E2E がない |
| J13 | ショップ購入 | `/shop` → shop-checkout | なし | J03 と合わせて要整備 |
| J14 | 断捨離フロー | `/danshari` | integration_test/real_world_danshari_integration_test.dart | 実データ系のみ |

### P2

| ID | Journey | 導線（route） | 既存カバレッジ | ギャップ |
|---|---|---|---|---|
| J15 | ランディング品質・初回獲得 | `/`（LP バリアント） | landing_hero_quality / landing_story_journey / lp_first_user_acquisition | 充足 |
| J16 | 法務ページ表示 | `/terms`、`/privacy`（visual regression の対象） | visual_regression.spec.ts | 充足 |
| J17 | ラボ/ゲーム群 | `/sea-shelter`、`/lumen-path`、`/neon-showcase`、`/typing-game`、`/sound-bloom` ほか | 個別 spec 多数（sea-shelter 群 12 本、time_horizon / philosophy_reading / savings_life_plan 等） | 充足（ただし P0/P1 に対して過剰） |

## 確定事項

1. Critical journey は上記 17 件（P0: 5、P1: 9、P2: 3）を正とする。
2. 最大のギャップは J01（認証付きフロー）で、#6938（#6963 を統合）が担当する。J03 の Stripe 経路と J04 はその次に優先する。
3. 既存 spec は P2 に偏っているため、新規 E2E の追加は P0 → P1 の順に行い、P2 の追加は行わない。
4. 各 journey のテストコマンド対応付けは #6858、CI 証跡とフレーキー切り分けは #6859 で扱う。
