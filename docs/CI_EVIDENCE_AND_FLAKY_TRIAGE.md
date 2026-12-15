# CI 証跡ノートとフレーキー切り分け手順

Issue #6859（親 #6671「E2E/結合テストカバレッジ整備」）の成果物。CI の証跡（evidence）の残し方と、フレーキー（flaky: 同一コードで pass/fail が揺れる失敗）が出た場合に route 単位で切り分ける手順を定める。コマンドの正は `docs/TEST_COMMAND_MAP.md`（#6858）、journey の定義は `docs/CRITICAL_JOURNEYS.md`（#6857）。

調査日: 2026-12-13 / 対象: main ブランチ

## 1. CI 証跡の残し方

### 1.1 証跡の所在（GitHub Actions artifact / summary）

| 証跡 | 生成元 | 内容 | 保持 |
|---|---|---|---|
| `analyzer-evidence` | ci.yml（Upload analyzer evidence） | `flutter analyze` の結果 JSON（`.ci-logs/analyzer/`） | 14 日 |
| `flutter-static-analysis-error-report` | ci.yml（失敗時のみ） | 静的解析の失敗レポート一式 | 14 日 |
| `deprecated-api-gate-evidence` | ci.yml | 廃止 API ゲートの `result.json` | 14 日 |
| `deno-lint-log` | ci.yml | Deno lint の生ログ | 14 日 |
| `impossible-task-degradation-report` | ci.yml | 劣化チェックの JSON | 14 日 |
| `vm-coverage-<shard>` | ci.yml（vm-tests） | シャード別カバレッジと `.ci-logs/vm-shard.json` | ワークフロー既定 |
| `playwright-report` | e2e-smoke.yml | Playwright の HTML レポートと失敗時トレース | ワークフロー既定 |
| Step summary | ci.yml ほか | `scripts/ci_job_summary.py` / `scripts/ci_failure_digest.py` がジョブサマリに要約を残す | run に紐づく |

### 1.2 証跡を残すときのルール

1. 失敗を報告するときは、必ず **run の URL + ジョブ名 + 失敗したテスト/spec 名**をセットで記録する。スクリーンショットだけで済ませない。
2. artifact は 14 日で消える。恒久的に残すべき証跡（障害分析、受け入れ確認）は、要約を Issue 本文へ転記し、run URL を併記する。
3. ローカル実行（integration_test など CI 必須チェック外）の結果も同じ形式で記録する: 実行コマンド（コマンドマップの表記どおり）、日時、対象 journey ID、pass/fail、失敗時は最初の失敗メッセージ。
4. PR では Minimal E2E 宣言ブロックに、実行したコマンドと証跡の所在（run URL / artifact 名）を書く（minimal-e2e-gate.yml が形式を検査する）。

### 1.3 失敗したチェックを WBS から追う手順

1. 主要ワークフローの失敗は `workflow-failure-handler.yml` が検知対象ワークフローについて Issue を起票する（対象は同ファイルの監視リスト）。
2. 起票された Issue は `issue-to-wbs.yml` の同期で WBS タスク化されるため、WBS 側からは「GitHub Issue 番号 → run URL → artifact」の順に辿れる。
3. 自動起票の対象外ワークフロー（ci.yml の個別ジョブ等）は、手動で Issue を起票し、1.2 の形式で run URL とジョブ名を本文に残す。起票後は同じく WBS に同期される。
4. クローズ条件は「同一チェックが後続 run で green になった run URL をコメントに残すこと」。推測で閉じない。

## 2. フレーキー切り分け手順（route 単位）

前提: フレーキーと断定する前に、まず**実バグでないこと**を確認する。同一変更で落ちた失敗を安易にフレーキー扱いしない。

### Step 1: 失敗の同定

- 失敗した spec / テスト名、対象 route（journey ID）、run URL を記録する。
- エラーの型を分類する: (a) アサーション失敗、(b) タイムアウト、(c) ブラウザ/環境エラー（起動失敗・ネットワーク）、(d) セットアップ失敗（依存取得・ビルド）。

### Step 2: 同一コマンドでの再現確認

- コマンドマップの該当コマンドをそのままローカルで実行する。Playwright は `--workers=1` を維持する。
- 対象 spec だけを個別指定して 3 回実行し、結果（pass/fail の内訳）を記録する。
  - 3 回とも fail → フレーキーではなく再現性のある失敗として扱い、Step 4 へ。
  - 揺れる → Step 3 へ。

### Step 3: route 単位の切り分け

- 失敗が**特定 route の spec に閉じる**かを確認する: 同じ journey の他 spec、別 route の spec をそれぞれ実行する。
  - 特定 route のみ揺れる → そのページの描画タイミング（非同期データ取得、アニメーション、フォント/画像ロード）を疑い、待機条件（`expect(locator).toBeVisible()` 等の自動待機に寄せているか、固定 `waitForTimeout` がないか）を spec と画面実装の両側で確認する。
  - 全 route で揺れる → 環境要因（ブラウザ版本、CI ランナーの負荷、外部ネットワーク）を疑い、run のセットアップログを確認する。
- Dart 側（VM テスト）の揺れは、対象テストファイル単体を 3 回実行して切り分ける。時刻・乱数・実ネットワーク依存が無いかを確認する。

### Step 4: 分類と記録

切り分け結果を以下のいずれかに分類し、Issue に記録する（1.2 の形式 + Step 2/3 の実行結果）。

| 分類 | 定義 | 次アクション |
|---|---|---|
| 実バグ | 同一コードで再現する | 通常のバグとして修正 PR を作る |
| フレーキー（テスト側） | 待機条件・固定スリープ・順序依存など spec 側の要因 | spec の待機条件を自動待機へ寄せる修正 PR |
| フレーキー（画面側） | 画面の非同期描画が不安定 | 画面側に安定した描画完了条件（Semantics / key / ロード完了状態）を用意する PR |
| 環境 | ブラウザ・ランナー・外部要因で再現性が無い | run の再実行で green を確認し、証跡として両 run の URL を残す。再発する場合は基盤側の Issue を切る |

### Step 5: 隔離（quarantine）の扱い

- 隔離は最終手段とする。やむを得ず対象 spec を CI の必須経路から外す場合は、理由と復帰条件を明記した Issue を必ず残し、journey のギャップ欄（`docs/CRITICAL_JOURNEYS.md`）にも隔離中であることを追記する。
- 隔離したままの放置を防ぐため、復帰条件は「原因修正 PR のマージ」または「直近 10 run で再発なし」のような検証可能な形で書く。

## 3. 関連ドキュメント

- `docs/CRITICAL_JOURNEYS.md`（#6857）: journey 一覧と優先度
- `docs/TEST_COMMAND_MAP.md`（#6858）: 工程別コマンド対応表
- `.github/workflows/workflow-failure-handler.yml`: 失敗の自動起票
- `.github/workflows/issue-to-wbs.yml`: Issue → WBS 同期
