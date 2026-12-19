# モバイル同時リリース判定チェックリスト — iOS / Android

Status: v1 (確定 / 次回モバイル同時リリースから使用する正本)
Date: 2026-12-18
Issue: https://github.com/kanta13jp1/my_web_app/issues/6842 (親: #1495)
Related:
- [`MOBILE_SIMULTANEOUS_RELEASE.md`](MOBILE_SIMULTANEOUS_RELEASE.md) — 同時リリース Runbook (build / 配布自動化)
- [`MOBILE_RELEASE_SPEC.md`](MOBILE_RELEASE_SPEC.md) — ストア公開方針 / 審査要件 / プロダクト判断
- [`RELEASE_CHECKLIST_ROLLBACK.md`](RELEASE_CHECKLIST_ROLLBACK.md) — Web 本番リリース / ロールバック Runbook
- リリースノート雛形: [`release-notes/MOBILE_RELEASE_NOTES_TEMPLATE.md`](release-notes/MOBILE_RELEASE_NOTES_TEMPLATE.md)

## 0. 目的と使い方

- 本書は iOS / Android **同時リリースの可否 (Go / No-Go) を判定する**ための確定チェックリストである。自動化側 (mobile-release-build workflow / metadata gate / distribution readiness gate) は既存 Runbook を正とし、本書はその結果を集約して判定する側を担う。
- 使い方: リリースごとに本書をコピーして記録欄を埋める (コピーは Issue / PR / リリースノート側に残す)。本書自体は判定基準の正本として更新し続ける。
- 署名 secrets の**値**は本書・Issue・PR のどこにも書かない。確認するのは「設定済みかどうか (boolean)」のみで、既存の distribution readiness gate の報告形式に合わせる。

## 1. リリース識別情報 (毎回記入)

| 項目 | 記入 |
| --- | --- |
| リリース名 / タグ | `mobile-v<version>` |
| versionName / build number (両プラットフォーム共通) |  |
| 対象コミット (main の SHA) |  |
| リリース担当 / 判定者 |  |
| 判定日時 |  |
| 配布先 | Android: Play Internal testing / iOS: TestFlight |

## 2. 共通ゲート (両プラットフォーム共通・全て必須)

- [ ] Android applicationId と iOS bundle identifier が共に `jp.kanta13.jibun` で一致している
- [ ] versionName / build number が iOS / Android で同期している (片方だけ先行していない)
- [ ] `flutter analyze` が 0 errors / 0 warnings
- [ ] `dart format --set-exit-if-changed` が pass
- [ ] Minimal E2E gate (対象 PR) が pass
- [ ] `python scripts/check_mobile_release_readiness.py` (metadata gate) が pass
- [ ] `python scripts/check_mobile_distribution_readiness.py --platform all` が pass
- [ ] アプリ表示名・アイコン・スプラッシュが両プラットフォームで同一の確定版である
- [ ] Privacy Policy URL (`/privacy`) が 200 でアクセス可能で、内容が現行のデータ取り扱いと一致している
- [ ] Supabase prod 接続 (認証含む) と Google ログインがモバイル shell で確認済み
- [ ] web-only 機能 (admin / 動画 pipeline 等) がモバイルで非表示または閲覧専用になっている
- [ ] メンタルヘルス免責文がストア説明文とアプリ内に表示される (該当ルートがある場合)

## 3. Android 固有ゲート

- [ ] AAB が `mobile-release-build.yml` (platform=android または all) で生成され、artifact を保持した
- [ ] AAB が release 署名で署名されている (debug 署名の fallback artifact は配布判定に使わない)
- [ ] 署名 secrets の設定有無 (boolean のみ): keystore / key alias / Play service account が全て設定済み
- [ ] Target API Level が Google Play の現行要件を満たす
- [ ] Play Console の Data Safety フォームが現行のデータ取り扱いと一致している
- [ ] adaptive icon が表示崩れなく表示される
- [ ] Play Internal testing へのアップロードが可能な状態である (Console 側の保留・警告なし)

## 4. iOS 固有ゲート

- [ ] iOS simulator CI build が `mobile-release-build.yml` で成功し、artifact を保持した
- [ ] `ios/Runner/PrivacyInfo.xcprivacy` (Privacy Manifest) が存在し、内容が現行 SDK / データ収集と一致している
- [ ] 署名 secrets の設定有無 (boolean のみ): team / App Store Connect API key / 証明書 / provisioning profile が全て設定済み
- [ ] TestFlight 向け IPA が生成できる見込みである (署名材料が揃っていない場合は §6 で No-Go または Android 先行を明記する)
- [ ] App Store の年齢レーティング / カテゴリ / プライバシー表示が現行内容と一致している
- [ ] iOS HIG 上の重大な表示崩れが対象画面にない

## 5. 同時リリース固有ゲート

- [ ] 両プラットフォームの artifact が**同一コミット**から生成されている
- [ ] `mobile-distribution-readiness.yml` を `require_distribution_secrets=true` で実行し、strict gate が green (strict gate が red の場合は §6 で同時リリース不可と判定する)
- [ ] 両プラットフォーム共通のプロダクトスモーク (起動 / ログイン / 主要画面遷移 / ログアウト) を同一チェック項目で実施し、両方 pass
- [ ] リリースノートが雛形 ([`release-notes/MOBILE_RELEASE_NOTES_TEMPLATE.md`](release-notes/MOBILE_RELEASE_NOTES_TEMPLATE.md)) で作成され、共通分とプラットフォーム別分が埋まっている
- [ ] 片方のみで発生する既知の問題が、既知の問題欄に明記されている (無言で片方だけ出す判断をしない)

## 6. 判定 (Go / No-Go)

| 判定 | 条件 |
| --- | --- |
| **Go (同時リリース可)** | §2〜§5 の必須項目が全て pass し、ブロッカーが 0 件 |
| **Conditional Go (片方先行)** | 共通ゲートは pass し、片方のプラットフォーム固有ゲートのみ未達。先行する側と後追いする側、後追いの条件と期限を記録欄に明記した場合のみ可 |
| **No-Go** | 共通ゲート未達、同一コミット artifact でない、strict distribution gate が red のまま、またはブロッカーが残っている |

判定記録:

| 項目 | 記入 |
| --- | --- |
| 判定結果 | Go / Conditional Go / No-Go |
| ブロッカー件数と内容 |  |
| Conditional Go の場合: 先行 / 後追いの内訳と後追い条件 |  |
| 判定者 / 判定日時 |  |

## 7. リリース後の確認と戻し方

- [ ] Android: Play Internal testing で対象 build が配信され、実機または配布先で起動確認した
- [ ] iOS: TestFlight で対象 build が配信され、起動確認した
- [ ] 両プラットフォームでバージョン表示がリリース識別情報 (§1) と一致する
- [ ] 重大な問題が出た場合: ストア側で新規配布を止め、修正 build を先行 internal / TestFlight で 1 週間 soak してから再配布する (段階配布の原則は [`MOBILE_RELEASE_SPEC.md`](MOBILE_RELEASE_SPEC.md) §2.1 / §5.3)
- [ ] Web 側のロールバックが必要な場合は [`RELEASE_CHECKLIST_ROLLBACK.md`](RELEASE_CHECKLIST_ROLLBACK.md) §5 に従う (モバイル配布と Web デプロイは別工程)

## 8. 非スコープ

- 署名 secrets の取得・登録そのもの (オーナーがストアアカウント側で実施する user-owned credentials 前提。本書は設定有無の確認のみ)
- 一般公開 (production track) の判定 (Phase 0 は Internal testing / TestFlight 限定。一般公開時は本書を改訂する)
- Web リリースの判定 ([`RELEASE_CHECKLIST_ROLLBACK.md`](RELEASE_CHECKLIST_ROLLBACK.md) が正本)
