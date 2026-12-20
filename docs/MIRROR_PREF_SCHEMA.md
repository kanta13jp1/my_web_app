# asset_pref_mirror pref_key スキーマ俯瞰

資産管理ページが `asset_pref_mirror`(user_id ごと・pref_key ごとに 1 行の jsonb
バックアップ。端末間同期/削除伝播に使用)へ書き込む全 pref_key の現行スキーマ。
集約方針・移行は [`MIRROR_PREF_AGGREGATION_MIGRATION.md`](MIRROR_PREF_AGGREGATION_MIGRATION.md) 参照。

行は `{ user_id, pref_key, value (jsonb), updated_at }`。下表は `value` の形。

## 現行 (書き込み対象)

| pref_key | value | 用途 | 書込 | 読出 |
|----|----|----|----|----|
| `asset_display_prefs_v1` | `{mode, section_overrides:{id:state}, section_override_deleted:[id]}` | 表示モード+セクション上書き+その削除tombstone(集約) | `_mirrorDisplayPrefs` | `_fetchDisplayPrefRows` / `_pullDeletedSectionIds` |
| `asset_inflow_prefs_v1` | `{deleted_ids:{ids:[id]}, gc:{max_count,max_age_days}}` | 入金削除tombstone + GC設定(集約) | `_mirrorInflowPrefs` | `_pullInflowDeletedIds` / `_loadTombstoneGcConfig` |
| `debt_payment_day_overrides` | `{debtId: day(1-31)}` | 負債ごとの支払日手動設定 | `_mirrorDebtPaymentDayOverrides` | `_restoreDebtPaymentDayOverridesFromMirror` |
| `debt_payment_day_override_deleted` | `{ids:[debtId]}` | 支払日上書きの削除tombstone | `_mirrorDebtOverrideDeleted` | `_pullDebtOverrideDeleted` |
| `revolving_credit_configs` | `{debtId: {monthlyAmount, creditLimit}}` | 負債(リボ払いカード)ごとのリボ設定額+利用限度額 | `_mirrorRevolvingConfigs` | `_restoreRevolvingConfigsFromMirror` |
| `revolving_credit_configs_deleted` | `{ids:[debtId]}` | リボ設定(リボOFF)の削除tombstone(clear伝播 / union マージ・backfill での復活防止) | `_mirrorRevolvingDeleted` | `_pullRevolvingDeleted` |
| `main_account_id` | `{id: '<accountId>'}` | 使用可能額の基準となるメインバンク口座ID | `_mirrorMainAccount` | `_restoreMainAccountFromMirror` |
| `watchlist_entries` | `{entries: [{assetType, group, memo, addedAt}]}` | ウォッチリスト項目(注目資産+グループ+メモ) | `_mirrorWatchlist` | `_restoreWatchlistFromMirror` |
| `watchlist_entries_deleted` | `{ids:[assetType]}` | ウォッチリスト項目の削除tombstone(clear伝播 / union マージでの復活防止) | `_mirrorWatchlistDeleted` | `_pullWatchlistDeleted` |
| `external_points_v1` | `{version: 1, records: [{id, programName, observedAt, balanceAfter, deltaPoints, ...}]}` | 京王ポイント等の外部ポイント記録履歴・残高(純資産・支出計上外) | `_saveExternalPoints` | `_loadExternalPoints` |
| `account_balance_history` | `{monthKey: {accountId: 残高}}` | 口座別月末残高履歴(負債トレンドの前月比用) | `_mirrorAssetBalanceHistory` | `_restoreAssetBalanceHistoryFromMirror` |
| `asset_medical_expense_entries_v1` | `{entries: [{id, date, category, amount, reimbursement_amount, memo}]}` | 医療費控除の明細エントリ (#7027 / 和集合マージ・同一 id はローカル優先) | `_mirrorMedicalExpenses` | `_restoreMedicalExpensesFromMirror` |
| `medical_expense_entries_deleted` | `{ids: [entryId]}` | 医療費明細の削除トゥームストーン (#7027) | `_mirrorMedicalExpenseDeleted` | `_pullMedicalExpenseDeleted` |
| `asset_creditor_contact_logs_v1` | `{logs: [{id, account_id, ...}]}` | 債権者への連絡ログ (#7027 / 追記専用・和集合マージ) | `_mirrorCreditorContactLogs` | `_restoreCreditorContactLogsFromMirror` |
| `asset_spending_value_custom_entries_v1` | `{entries: [{id, date, amount, description, category, sourceLabel}]}` | 支出価値のカスタム分類エントリ (#7027 / 和集合マージ) | `_mirrorSpendingValueCustomEntries` | `_restoreSpendingValueFromMirror` |
| `spending_value_custom_entries_deleted` | `{ids: [entryId]}` | 支出カスタム分類の削除トゥームストーン (#7027) | `_mirrorSpendingCustomDeleted` | `_pullSpendingCustomDeleted` |
| `asset_spending_value_overrides_v1` | `{fingerprint: categoryName}` | 支出価値の手動上書き (#7027 / キー和集合・ローカル優先) | `_mirrorSpendingValueOverrides` | `_restoreSpendingValueFromMirror` |
| `asset_auto_transfer_settings_v1` | `{enabled, execution_mode, notify_on_execution, extra_safety_buffer}` | 自動振替 (口座間) の設定 (#7027 / 未設定端末のみ採用) | `_mirrorAutoTransferSettings` | `_restoreAutoTransferSettingsFromMirror` |
| `asset_debt_danger_settings_v1` | `{repayment_to_income_threshold, stagnant_months_threshold, banner_dismissed}` | 借入危険度アラート設定 (#7027 / 未設定端末のみ採用) | `_mirrorDebtDangerSettings` | `_restoreDebtDangerSettingsFromMirror` |
| `asset_payment_reminder_settings_v1` | `{enabled, daysBefore, pushEnabled, emailDigestEnabled, customLateFeeAnnualRates}` | 支払リマインダー設定 (#7027 / 未設定端末のみ採用) | `_mirrorPaymentReminderSettings` | `_restorePaymentReminderSettingsFromMirror` |
| `asset_minimum_safety_balance_v1` | `{amount: N}` | 最低安全残高 (#7027 / 未設定端末のみ採用) | `_mirrorMinimumSafetyBalance` | `_restoreSafetyPrefsFromMirror` |
| `asset_safety_envelope_enabled_v1` | `{enabled: bool}` | 生活防衛費エンベロープ有効フラグ (#7027 / 未設定端末のみ採用) | `_mirrorSafetyEnvelopeEnabled` | `_restoreSafetyPrefsFromMirror` |
| `asset_safety_envelope_amount_v1` | `{amount: N}` | 生活防衛費エンベロープ金額 (#7027 / 未設定端末のみ採用) | `_mirrorSafetyEnvelopeAmount` | `_restoreSafetyPrefsFromMirror` |
| `asset_suspended_debt_accounts_v1` | `{ids: [accountId]}` | 返済停止 (suspended) 口座の指定 (#7027 / 和集合マージ) | `_mirrorSuspendedDebtAccounts` | `_restoreSafetyPrefsFromMirror` |
| `asset_lump_sum_requested_accounts_v1` | `{ids: [accountId]}` | 一括返済リクエスト済み口座 (#7027 / 和集合マージ) | `_mirrorLumpSumRequestedAccounts` | `_restoreSafetyPrefsFromMirror` |

> `account_balance_history` の書込は全量 upsert (行置換) のため、送信前に
> サーバ現在値を `mergeRemote` でローカルへ和集合マージし、ローカル ∪ サーバ
> を送信値にする (部分的なローカル履歴でサーバにしか無い月を消さない /
> #6850)。復元も同じく和集合マージで非破壊。保持期間はローカルと同じ
> 最新13ヶ月。サーバ値の取得に失敗した場合は upsert 自体を行わない。

> 入金予定の実体は別テーブル `asset_expected_inflow_items`(本表の対象外)。

> `main_account_id` はスカラのため削除トゥームストーン不要(`{id:''}` の upsert で
> 「未設定」を全端末へ伝播)。読みは集約ミラー優先・無ければローカル
> (`asset_management_main_account_id_v1`)へフォールバックし、ローカルに既存値が
> ある端末はミラーで上書きしない(安全側復元)。
> `watchlist_entries` は当初「空 `entries` の全件置換で削除も伝播」する想定で
> トゥームストーン不要としていたが、クロスデバイス復活対策で復元を **union マージ**
> (additive)へ変えたため全件置換が成立しなくなり、PR #3402 で削除トゥームストーン
> `watchlist_entries_deleted` を追加(`asset_watchlist_entries_v1` フォールバックは
> 維持)。詳細は下記「tombstone (削除伝播) の構成」を参照。
> なお表示モードの実験ログ(`display_mode_events` テーブル)と復元辞退フラグ
> (`asset_management_restore_declined_v1`)は意図的に端末ローカルのまま
> (前者は専用サーバテーブルへ別途記録済 / 後者は端末ごとの UX 状態)。

> `revolving_credit_configs` は当初、設定の有無を map のキー有無で表現し(リボOFF=
> キー削除)、空 map の upsert で「設定なし」を全端末へ伝播できるとして削除
> トゥームストーン不要としていた。しかしクロスデバイス復活対策で復元を **union
> マージ + backfill** に変えた結果、additive マージはキー削除を表現できず backfill が
> 削除済み設定を復活させてしまうため、PR #3400 で削除トゥームストーン
> `revolving_credit_configs_deleted` を追加(削除サイトで `addId` / リボ再設定で
> `removeId` し、union 復元を tombstone-aware 化)。読みは集約ミラー優先・無ければ
> ローカル(`asset_revolving_credit_configs_v1`)へフォールバックし、ローカルに
> 既存設定がある端末はミラーで上書きしない(オフライン編集の握り潰し防止 /
> 安全側復元)。詳細は下記「tombstone (削除伝播) の構成」を参照。

## Legacy (読みフォールバックのみ / 書き込み停止済 / 撤去予定)

集約行へ移行済み。新クライアントは書かず、boot 時の集約 upsert と同時に
best-effort delete される(Phase 2)。読みは集約行が無い場合のみ参照。

| pref_key | 集約先 | サブキー |
|----|----|----|
| `display_mode` | `asset_display_prefs_v1` | `mode` |
| `section_overrides` | 〃 | `section_overrides` |
| `section_override_deleted` | 〃 | `section_override_deleted` |
| `inflow_deleted_ids` | `asset_inflow_prefs_v1` | `deleted_ids` |
| `inflow_tombstone_gc` | 〃 | `gc` |

## tombstone (削除伝播) の構成

「一度消したものを他端末/サーバ残存から復活させない」ため、削除 ID 集合を
`MirrorTombstoneStore`(GC 付き)で管理し mirror 往復する。7 ドメイン:

1. 入金予定削除 → `asset_inflow_prefs_v1.deleted_ids`
2. セクション上書き削除 → `asset_display_prefs_v1.section_override_deleted`
3. 支払日上書き削除 → `debt_payment_day_override_deleted`
4. ウォッチリスト項目削除 → `watchlist_entries_deleted`(PR #3402)
5. リボ設定削除 → `revolving_credit_configs_deleted`(PR #3400)
6. 医療費明細削除 → `medical_expense_entries_deleted`(#7027)
7. 支出カスタム分類削除 → `spending_value_custom_entries_deleted`(#7027)

> #7027 の移行メモ: リスト型の書込は残高履歴と同じく「送信前にサーバ現在値を
> 和集合マージしてから upsert」し、取得失敗時は upsert しない (非破壊)。
> 設定値・スカラ (自動振替 / 危険度 / リマインダー / 最低安全残高 /
> エンベロープ) はメイン口座と同じ安全側復元 (ローカル未設定の端末だけ
> サーバ値を採用し、サーバ行が無ければローカルをバックフィル)。
> 返済停止・一括依頼の ID 集合は追加のみの UI のため和集合マージで足り、
> トゥームストーンは不要。サブスク監査の未確認トゥームストーン
> (`asset_subscription_audit_unconfirmed_v1`) は `subscription_audit_state`
> の v2 payload (`{v:2, checked, unconfirmed}`) に既に含まれて往復して
> いるため、#7027 では追加移行なし (現行どおり)。

#4 / #5 はいずれも復元を「ローカル空のときだけ全置換/全件置換」から **union マージ**
へ変えた副作用で追加されたもの。additive な union は単体ではキー/項目の削除を
表現できず、backfill(サーバに無くローカルに有る値の再 upload)が削除済みデータを
復活させてしまうため、削除サイトで `addId`・再追加で `removeId` するトゥームストーン
を mirror 往復し、union 復元/backfill を tombstone-aware 化している(支払日上書き #3 と
同じパターン)。各削除トゥームストーンは boot 時に取り込み(`_pullWatchlistDeleted` /
`_pullRevolvingDeleted`)、`mergeRemoteIds` で他端末の削除を反映してローカルからも除去する。

## 入金予定実体 (`asset_expected_inflow_items` テーブル) の削除伝播 — 整理 (part 296)

入金予定の**実体行**は別テーブル `asset_expected_inflow_items` にあるが、その
**削除伝播は上記 tombstone #1 が既にカバーしている**ため、items 専用の追加
ラウンドトリップは不要(結論)。具体的な流れ:

- 端末A で削除 → `_deleteInflowMirror(id)` がサーバ行を削除 **かつ**
  `_mirrorInflowPrefs` が `deleted_ids` に id を追加 (tombstone をミラー)。
- 端末B の boot → `_pullInflowDeletedIds` が tombstone を取り込み
  `applyRemoteDeletedIds` で**ローカルの該当 item を削除**(復活防止)。
- `mergeFromMirrorRows` / `restoreFromMirrorRows` は tombstone 済み id を除外。

`restoreFromMirrorRows` が「ローカル空のときだけ全復元」なのは安全側の初期復元
専用であり、削除伝播はあくまで tombstone 経路で成立している(= 「復元のみ」では
ない)。よって items に新規の削除ミラーは追加しない。

> 強いて残る差分: items は `_mirrorInflowToSupabase` で**行ごと upsert** する一方、
> tombstone は集約 1 行。行ごと upsert の集約化は別テーマ (実体データのため本 doc の
> pref 集約とはスコープが異なる)。

## 同期ステータス指標 (未同期 = この端末のみ の可視化)

ローカル優先で読む構成のため「サーバ未同期 = 他端末に出ない」状態を画面で可視化する
(`lib/services/asset_sync_status.dart` の `AssetSyncStatusSummary` / page の
`_refreshSyncSources`)。各データ領域の出所 (`AssetSyncSource`: synced / localOnly / empty)
を判定:

- **pref 系** (`main_account_id` / `watchlist_entries` / `revolving_credit_configs` /
  `debt_payment_day_overrides`): boot/保存時に `asset_pref_mirror` を 1 回 select し、
  現在値と行の payload が一致すれば synced (`verifyAssetPreferenceSync`)。
- **入金** (`inflow`): `asset_expected_inflow_items` の自ユーザ行を select し、
  ミラー行と同形へ正規化した現在値 (単発 + ルール) と一致すれば synced。
  削除トゥームストーン (`asset_inflow_prefs_v1.deleted_ids`) がサーバ未反映なら
  未同期 (localOnly)。
- **月次state** (`monthlyState`): `AssetLiabilityRepository.loadRemoteMonth` で
  サーバの月次state を読み、正規化 payload (識別子・編集時刻を除く
  `toSyncVerificationJson`) が現在値と一致すれば synced。未公開の編集
  ジャーナル (`hasPendingMonthEdits`) が残る月は未同期 (localOnly)。
  リモート同期が無効な構成では端末のみ (localOnly) として扱う。
- **未ログイン時**: 何も同期されないため、データのある領域はすべて localOnly。

UI = 全体ステータスバナー (`Key('asset_sync_status_chip')`) ＋ 未同期バッジ列
(`Key('asset_unsynced_badge_row')` / 各 `Key('asset_unsynced_badge_<domain>')`)。
将来の正本化計画は [`LOCAL_PERSISTENCE_RETIREMENT_ROADMAP.md`](LOCAL_PERSISTENCE_RETIREMENT_ROADMAP.md)。
