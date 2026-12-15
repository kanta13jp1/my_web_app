# 工程別テストコマンドマップ

Issue #6858（親 #6671「E2E/結合テストカバレッジ整備」）の成果物。工程ごとに決定的（deterministic）に実行できるテストコマンドを対応表化し、CI 設定（`.github/workflows/`）と一致させる。Critical journey の定義は `docs/CRITICAL_JOURNEYS.md`（#6857）を正とする。

調査日: 2026-12-13 / 対象: main ブランチ

## 決定性の原則

- ローカルと CI で**同一コマンド**を使う。本書のコマンドは CI の `run:` 行から転記したもの（差異がある場合は CI 側を正とする）。
- Playwright の smoke 系は CI と同じく `--workers=1` で直列実行する（並列度を上げると描画待ちが揺らぐ）。
- VM テストは CI で 2 シャードに分割される。ローカル全件実行と CI の対応は第2表のとおり。
- 失敗時の切り分け手順と証跡の残し方は `docs/CI_EVIDENCE_AND_FLAKY_TRIAGE.md`（#6859）に従う。

## 第1表 工程別コマンド

| 工程 | 目的 | ローカルコマンド | CI 対応 |
|---|---|---|---|
| 静的検査（Dart） | 型・ Lint・整形を 0 エラーで強制 | `python scripts/quality_gate.py --analyze-only` / `dart format --output=none --set-exit-if-changed .` | ci.yml `lint-and-test`（Analyze code / Check formatting） |
| 静的検査（廃止 API） | 廃止予定 API の混入検出 | `python test/scripts/check_deprecated_api_gate.py` | ci.yml `lint-and-test`（Verify deprecated API rejection） |
| 静的検査（Edge Functions） | import 整合と Deno lint 0 エラー | `python scripts/check_edge_function_imports.py` / `deno lint --config supabase/functions/deno.json supabase/functions/` | ci.yml `lint-and-test`（Check Edge Function imports / Deno lint） |
| 単体・Widget（VM） | Dart 単体・Widget テスト全件 | `flutter test`（全件）または `python scripts/run_vm_test_shard.py --total-shards=2 --shard-index=<0|1>`（CI 同等） | ci.yml `vm-tests`（shard 0 / 1）→ `ci-complete` |
| Web スモーク | Web 専用 import とブラウザロックの回帰 | `flutter test --platform chrome test/web_import_smoke_test.dart` / `flutter test --platform chrome test/web/business_execution_lock_test.dart`（npm では `npm run quality:browser` が前者） | ci.yml `lint-and-test`（Run web import smoke tests / Run business execution browser lock tests） |
| 結合（integration_test） | 実フローに近い結合確認 | `flutter test integration_test/payslip_review_test.dart` / `flutter test integration_test/real_world_danshari_integration_test.dart` | 専用 CI は無し（ローカル・リリース前確認用。下記注記） |
| E2E 公開 smoke（Playwright） | 公開ページのシェル返却と visual evidence | `npm ci` 後 `npm run e2e:smoke -- --project=chromium --workers=1` / `npm run e2e:visual -- --project=chromium --project=mobile-chrome --workers=1` | e2e-smoke.yml |
| E2E ビジュアル回帰（Playwright） | LP・法務ページのスナップショット | `npm run e2e:visual:regression` | e2e-smoke.yml の visual evidence 系 + visual-regression.yml（Flutter 側） |
| E2E 業務実行（Playwright） | 業務実行ロック系の専用 config 実行 | `npm run e2e:business-execution -- --forbid-only` | ci.yml `lint-and-test` 内の Playwright 実行 |
| Edge 単体（Deno） | Edge Functions の単体テスト | `deno test --allow-all --no-check --config supabase/functions/deno.json supabase/functions/` | ci.yml `lint-and-test`（Deno test） |
| ビルド確認 | Web リリースビルドの成立 | `flutter build web --release --pwa-strategy=none --dart-define=LANDING_GOOGLE_LOGIN_ENABLED=true` | ci.yml `lint-and-test`（Build web (production)） |
| PR 宣言ゲート | PR 本文の Minimal E2E 宣言と証跡スコープの検査 | （コマンドなし。PR 本文に宣言ブロックを記載） | minimal-e2e-gate.yml / ai-review-merge-gate.yml |

注記: integration_test は現行 CI の必須チェックに含まれていない。J05 / J14 の結合確認はリリース前にローカルで実行し、結果を PR または Issue に記録する（証跡の残し方は #6859 の手順に従う）。

## 第2表 Critical journey とテストの対応

| ID | Journey | 主なテスト資産 | 実行コマンド |
|---|---|---|---|
| J01 | 訪問→登録→ログイン→ホーム | 公開 smoke（シェルのみ）。認証付き E2E は #6938 で追加予定 | `npm run e2e:smoke -- --project=chromium --workers=1` |
| J02 | 資産管理: 残高・負債の閲覧と記録 | `test/e2e/workbook_evidence_flow_test.dart`（Dart E2E）、資産系 VM テスト | `flutter test test/e2e/workbook_evidence_flow_test.dart` / VM シャード |
| J03 | 課金: プラン購入→購読状態の反映 | `test/e2e/paddle_sandbox_checkout.spec.ts`（Paddle sandbox のみ。Stripe 本経路は未整備） | `npx playwright test test/e2e/paddle_sandbox_checkout.spec.ts --project=chromium --workers=1` |
| J04 | AI大学: コンテンツ学習と provider.chat | EF 側 Deno テスト | `deno test --allow-all --no-check --config supabase/functions/deno.json supabase/functions/` |
| J05 | 給与明細レビュー | `integration_test/payslip_review_test.dart` | `flutter test integration_test/payslip_review_test.dart` |
| J06 | ブログ閲覧 | 未整備 | - |
| J07 | ノート作成・編集 | 未整備 | - |
| J08 | プロジェクト管理（ガント） | 公開 smoke（シェルのみ） | `npm run e2e:smoke -- --project=chromium --workers=1` |
| J09 | 地方選挙データ閲覧 | 未整備 | - |
| J10 | AI 文章アシスタント | EF 側 Deno テスト | Deno test（上記） |
| J11 | 設定変更とアカウント削除 | 未整備 | - |
| J12 | リファラル | 公開 smoke（シェルのみ） | `npm run e2e:smoke -- --project=chromium --workers=1` |
| J13 | ショップ購入 | 未整備（J03 と合わせて整備） | - |
| J14 | 断捨離フロー | `integration_test/real_world_danshari_integration_test.dart` | `flutter test integration_test/real_world_danshari_integration_test.dart` |
| J15 | ランディング品質・初回獲得 | `landing_hero_quality` / `landing_story_journey` / `lp_first_user_acquisition` spec | `npx playwright test test/e2e/landing_hero_quality.spec.ts test/e2e/landing_story_journey.spec.ts --project=chromium --workers=1` |
| J16 | 法務ページ表示 | `test/e2e/visual_regression.spec.ts` | `npm run e2e:visual:regression` |
| J17 | ラボ/ゲーム群 | 個別 spec 多数（sea-shelter 群ほか） | `npm run e2e -- --project=chromium --workers=1`（対象 spec を個別指定するのが原則） |

## 第3表 CI ワークフローと必須チェック

| ワークフロー | トリガー | 担う工程 | 備考 |
|---|---|---|---|
| ci.yml | pull_request / push / workflow_dispatch / workflow_call | 静的検査・VM テスト（2シャード）・Web スモーク・ビルド | `ci-complete` が必須チェック名「Lint, Format, and Test」を代表する |
| e2e-smoke.yml | pull_request ほか | Playwright 公開 smoke + visual evidence + jwenv 入力チェック | 証跡は `playwright-report` artifact |
| minimal-e2e-gate.yml | pull_request / workflow_run | Minimal E2E 宣言の検査、Playwright 証跡コントラクト、公開 E2E 安定性 smoke | docs のみの変更はスキップ判定あり |
| visual-regression.yml | pull_request ほか | Flutter Web のビジュアル回帰（レビュー済みベースラインとの比較） | ベースライン更新はレビュー前提 |
| ai-review-merge-gate.yml | pull_request | AI レビュー証跡の検査 | High-risk 証跡セクションの形式は PR 本文に記載 |

## 運用ルール

1. 新規テストを追加したら、本書の第1表・第2表の対応行を同じ PR で更新する。
2. CI のコマンドを変更したら、本書の転記を同じ PR で更新する（CI が正）。
3. journey の追加・優先度変更は `docs/CRITICAL_JOURNEYS.md` 側を先に更新し、本書の第2表を追随させる。
