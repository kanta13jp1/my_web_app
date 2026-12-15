# Fail-Open アーキテクチャ設計レビュー記録

Issue #6979（親 #6802「外部API/SaaS連携の耐障害・Fail-Openアーキテクチャ設計」）の成果物。設計文書 2 件（#6977 / #6978）について、コードベースと棚卸し文書（#6976）を照合するレビューを行い、確定版とする。

レビュー日: 2026-12-13 / 対象: main ブランチ

## レビュー対象

| 文書 | Issue | 内容 |
|---|---|---|
| `docs/FAIL_OPEN_FALLBACK_DESIGN.md` | #6977 | サービス別フォールバック設計（Fail-Open 方針） |
| `docs/FAIL_OPEN_DATA_CONSISTENCY_DESIGN.md` | #6978 | データ整合性保証の設計（リトライ/冪等性） |
| `docs/EXTERNAL_DEPENDENCY_FAILURE_MATRIX.md` | #6976 | 入力となった外部依存マトリクス |

## 照合結果（主張と実コードの突合）

| # | 設計側の主張 | 照合先 | 結果 |
|---|---|---|---|
| 1 | Stripe の依存は schedule-hub / stripe-webhook / shop 系 / account-lifecycle | マトリクス（#6976）の依存箇所一覧 | 一致 |
| 2 | webhook 冪等化は #6812 で対応中であり本設計の前提 | マトリクスの備考 | 一致。前提として明記済み |
| 3 | Slack / Discord は `notification_channels.ts` の共通基盤で相互代替可能 | マトリクスの備考（Discord と同じ基盤） | 一致 |
| 4 | FireCrawl は `stdlib_html` への切替が実装済み | マトリクスの備考（5 サービス中で唯一の実装済みフォールバック） | 一致 |
| 5 | 読み取り失敗と空を区別し backfill しない原則は実装済み | `asset_liability_repository.dart` の `loadMonthlySnapshots`（失敗時はローカルを返し backfill しない） | 一致 |
| 6 | 集約ミラーの採否は `resolveMirrorRead` の LWW（同時刻はローカル維持、ローカル timestamp 無しはミラー採用） | `lib/services/asset_mirror_read_policy.dart` | 一致 |
| 7 | tombstone は 5 ドメインで削除伝播する | 棚卸し（#6847）の削除節 | 一致 |
| 8 | 月次状態は pending base + 編集マージ、手動同期は競合時に非破壊停止 | 棚卸し（#6847）の競合節 / `asset_liability_repository.dart` の手動同期 | 一致 |
| 9 | 未同期変更は dirty keys に残り再送対象になる | 棚卸し（#6847）の再試行節（`asset_sync_dirty_keys_v1`） | 一致 |

## レビューで検出して修正した点

1. **フラグ名の不一致（#6978 → 修正済み）**: 整合性設計の草稿は LWW 有効化フラグを `ASSET_MIRROR_READ_AUTHORITATIVE` と記載していたが、実コード（`asset_mirror_read_policy.dart` の `flagName`）は `ASSET_MIRROR_READS_AUTHORITATIVE`。コードを正として設計文書を修正した。
2. **棚卸し側の同種の不一致（指摘のみ）**: `docs/ASSET_STORAGE_KEY_INVENTORY.md`（#6847）にも同じ誤記（`ASSET_MIRROR_READ_AUTHORITATIVE`）がある。本レビューに合わせて当該 1 行を実コードの表記へ修正した。

## 残課題（設計の範囲外として切り分け）

| 課題 | 扱い |
|---|---|
| Stripe webhook 冪等化の実装完了 | #6812（対応中）。本設計はその完了を前提とする |
| 通知の重複防止キーとチャネル代替の実装 | 未実装。実装時は #6977 / #6978 を入力にサービス単位で別 Issue を切る |
| LWW（サーバ正本化）の本番有効化 | フラグ既定 OFF のまま。有効化は本番データ分布の確認を前提とする別判断 |
| 購読状態リコンサイルの実装 | 未実装。#6977 の Stripe 設計に基づき別 Issue で扱う |

## 確定

- `docs/FAIL_OPEN_FALLBACK_DESIGN.md` と `docs/FAIL_OPEN_DATA_CONSISTENCY_DESIGN.md` を、親 #6802 の設計成果物として**確定版**とする。
- 設計原則（読み取りは開き、書き込みと課金は閉じる／失敗と空を区別する／競合は破壊せず止める／再送は outbox に残す）は、今後の外部連携の実装レビューで参照する。
- 実装フェーズへ進む場合は、本レビューの残課題表からサービス単位で Issue を起こすこと。
