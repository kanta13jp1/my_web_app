# 資産関連 storage キー棚卸し

Issue #6847（親 #5334「資産管理: ローカル依存を解消し全ユーザーデータをサーバ永続化する」）の成果物。全資産関連 storage キーについて、保存先・復元・削除・所有者・競合・再試行の扱いを一覧化する。

調査日: 2026-12-13 / 対象: main ブランチ（lib/ 配下の資産関連コード全件走査）

## 保存先アーキテクチャ（3層）

1. **端末ローカル**: SharedPreferences（Web ではブラウザストレージ）。全キーの一次保存先。
2. **汎用ミラー**: Supabase テーブル `asset_pref_mirror`（PK: user_id + pref_key、value は jsonb、RLS で本人のみ）。キー単位で端末間同期と削除伝播を行う。詳細スキーマは `docs/MIRROR_PREF_SCHEMA.md`。
3. **専用テーブル**: 月次状態・入金予定など、構造化された実体を持つものは専用テーブルに保存する（第3表）。

## 第1表 ローカル prefs キー（76 件）

| キー | 所有者（store / ファイル） | 保存先 | 対応ミラー pref_key |
|---|---|---|---|
| `asset_account_balance_history_v1` | asset_account_balance_history_store.dart | ローカル + ミラー | account_balance_history |
| `asset_ai_summary_last_attempt_v1` | asset_management_page.dart | ローカルのみ | - |
| `asset_alert_dismissed_ids_v1` | asset_alert_dismissal_store.dart | ローカルのみ | - |
| `asset_auto_transfer_audit_log_v1` | asset_auto_transfer_service.dart | ローカルのみ | - |
| `asset_auto_transfer_settings_v1` | asset_auto_transfer_service.dart | ローカル + ミラー | asset_auto_transfer_settings_v1 (#7027) |
| `asset_card_usage_policies_v1` | asset_card_usage_policy_store.dart | ローカル + ミラー | card_usage_policies |
| `asset_category_budgets_v1` | asset_category_budget_store.dart | ローカル + ミラー | category_budgets |
| `asset_chat_mask_money_amounts_v1` | asset_chat_privacy_settings_service.dart | ローカルのみ | - |
| `asset_creditor_contact_logs_v1` | asset_creditor_contact_service.dart | ローカル + ミラー | asset_creditor_contact_logs_v1 (#7027) |
| `asset_debt_danger_settings_v1` | asset_debt_danger_service.dart | ローカル + ミラー | asset_debt_danger_settings_v1 (#7027) |
| `asset_debt_discipline_reconciled_v1` | asset_debt_discipline_reconciliation_store.dart | ローカル + ミラー | debt_discipline_reconciled |
| `asset_display_prefs_v1` | asset_management_page.dart | ローカル + ミラー | asset_display_prefs_v1（集約行と同名） |
| `asset_expected_inflow_deleted_ids_v1` | asset_expected_inflow_store.dart | ローカル + ミラー | asset_inflow_prefs_v1 の deleted_ids に集約 |
| `asset_expected_inflow_rules_v1` | asset_expected_inflow_store.dart | ローカル + 専用テーブル（asset_expected_inflow_items） | - |
| `asset_expected_inflows_v1` | asset_expected_inflow_store.dart | ローカル + 専用テーブル（asset_expected_inflow_items） | - |
| `asset_inflow_prefs_v1` | asset_management_page.dart | ローカル + ミラー | asset_inflow_prefs_v1（集約行と同名） |
| `asset_liability_billing_confirmed_accounts_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_card_billing_accounts_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_card_statement_lines_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_confirmed_payment_days_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_debt_payment_day_overrides_v1` | asset_liability_monthly_state_store.dart | ローカル + ミラー | debt_payment_day_overrides |
| `asset_liability_default_card_billing_accounts_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_default_payment_source_accounts_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_income_plans_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_monthly_actual_payments_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_monthly_annual_rate_evidences_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_monthly_annual_rate_overrides_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_monthly_payment_difference_reasons_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_monthly_payment_overrides_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_monthly_snapshots_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_paid_accounts_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_payment_source_accounts_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_recurring_income_templates_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_state_updated_at_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_liability_sync_audit_logs_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（asset_liability_sync_audit_logs） | - |
| `asset_liability_transfer_tasks_v1` | asset_liability_monthly_state_store.dart | ローカル + 専用テーブル（monthly_states） | - |
| `asset_lump_sum_requested_accounts_v1` | asset_management_page.dart | ローカル + ミラー | asset_lump_sum_requested_accounts_v1 (#7027) |
| `asset_management_display_mode_events_v1` | asset_management_display_mode_store.dart | ローカルのみ | - |
| `asset_management_display_mode_v1` | asset_management_display_mode_store.dart | ローカル + ミラー | asset_display_prefs_v1 の mode に集約（legacy: display_mode） |
| `asset_management_display_restore_declined_v1` | asset_management_display_mode_store.dart | ローカルのみ | - |
| `asset_management_main_account_id_v1` | asset_management_main_account_store.dart | ローカル + ミラー | main_account_id |
| `asset_management_section_override_deleted_v1` | asset_management_display_mode_store.dart | ローカル + ミラー | asset_display_prefs_v1 の section_override_deleted に集約（legacy: section_override_deleted） |
| `asset_management_section_overrides_v1` | asset_management_display_mode_store.dart | ローカル + ミラー | asset_display_prefs_v1 の section_overrides に集約（legacy: section_overrides） |
| `asset_medical_expense_entries_v1` | asset_tax_deduction_service.dart | ローカル + ミラー | asset_medical_expense_entries_v1 (#7027) |
| `asset_minimum_safety_balance_v1` | asset_management_page.dart | ローカル + ミラー | asset_minimum_safety_balance_v1 (#7027) |
| `asset_payment_reminder_delivered_v1` | asset_payment_reminder_service.dart | ローカルのみ | - |
| `asset_payment_reminder_settings_v1` | asset_payment_reminder_service.dart | ローカル + ミラー | asset_payment_reminder_settings_v1 (#7027) |
| `asset_recurring_fixed_costs_v1` | asset_recurring_fixed_cost_store.dart | ローカル + ミラー | recurring_fixed_costs |
| `asset_recurring_ignored_v1` | asset_recurring_suggestion_ignore_store.dart | ローカル + ミラー | recurring_suggestion_ignored |
| `asset_recurring_income_ignored_v1` | asset_management_page.dart | ローカル + ミラー | recurring_income_suggestion_ignored |
| `asset_recurring_income_template_deleted_ids_v1` | asset_liability_repository.dart | ローカルのみ | - |
| `asset_revolving_credit_configs_v1` | asset_revolving_credit_config_store.dart | ローカル + ミラー | revolving_credit_configs |
| `asset_safety_envelope_amount_v1` | asset_management_page.dart | ローカル + ミラー | asset_safety_envelope_amount_v1 (#7027) |
| `asset_safety_envelope_enabled_v1` | asset_management_page.dart | ローカル + ミラー | asset_safety_envelope_enabled_v1 (#7027) |
| `asset_salary_amount_v1` | asset_salary_amount_store.dart | ローカル + ミラー | salary_amount |
| `asset_salary_day_v1` | asset_salary_day_store.dart | ローカル + ミラー | salary_day |
| `asset_salary_inflow_prompt_dismissed_v1` | asset_management_page.dart | ローカルのみ | - |
| `asset_salary_reset_ack_cycle_v1` | asset_salary_reset_marker_store.dart | ローカル + ミラー | salary_reset_ack_cycle |
| `asset_spending_value_custom_entries_v1` | asset_spending_value_classification_service.dart | ローカル + ミラー | asset_spending_value_custom_entries_v1 (#7027) |
| `asset_spending_value_overrides_v1` | asset_spending_value_classification_service.dart | ローカル + ミラー | asset_spending_value_overrides_v1 (#7027) |
| `asset_subscription_audit_state_v1` | asset_subscription_audit_store.dart | ローカル + ミラー | subscription_audit_state |
| `asset_subscription_audit_unconfirmed_v1` | asset_subscription_audit_store.dart | ローカル + ミラー | subscription_audit_state の v2 payload に集約 (既存) |
| `asset_subscription_duplicate_ignored_v1` | asset_management_page.dart | ローカル + ミラー | subscription_duplicate_ignored |
| `asset_suspended_debt_accounts_v1` | asset_management_page.dart | ローカル + ミラー | asset_suspended_debt_accounts_v1 (#7027) |
| `asset_sync_dirty_keys_v1` | asset_sync_dirty_keys_store.dart | ローカルのみ | - |
| `asset_sync_timestamps_v1` | asset_sync_timestamp_store.dart | ローカルのみ | - |
| `asset_tax_deduction_tools_enabled_v1` | asset_tax_deduction_service.dart | ローカルのみ | - |
| `asset_watchlist_entries_v1` | asset_watchlist_service.dart | ローカル + ミラー | watchlist_entries |
| `debt_payment_day_override_deleted_v1` | asset_management_page.dart | ローカル + ミラー | debt_payment_day_override_deleted |
| `external_points_v1` | asset_external_points_store.dart | ローカル + ミラー | external_points_v1（同名） |
| `inflow_tombstone_gc_v1` | asset_expected_inflow_store.dart | ローカル + ミラー | asset_inflow_prefs_v1 の gc に集約 |
| `recurring_fixed_cost_tombstone_pending_v2_migrated` | asset_management_page.dart | ローカルのみ | - |
| `recurring_fixed_costs_deleted_v1` | asset_management_page.dart | ローカル + ミラー | recurring_fixed_costs_deleted |
| `revolving_credit_configs_deleted_v1` | asset_management_page.dart | ローカル + ミラー | revolving_credit_configs_deleted |
| `watchlist_entries_deleted_v1` | asset_management_page.dart | ローカル + ミラー | watchlist_entries_deleted |
| `asset_monthly_state_pending_base_v1:{userId}:{monthKey}` | asset_liability_repository.dart | ローカルのみ | - |

最後の1件は動的キー（ユーザー・月ごとに生成される、月次状態の競合解決用 pending base）。

## 第2表 ミラー pref_key（asset_pref_mirror）

現行の書き込み対象 24 件 + legacy（読みフォールバックのみ）5 件。value の形は `docs/MIRROR_PREF_SCHEMA.md` が正（本書では所在の確定に留める）。

| pref_key | 種別 | 対応ローカルキー |
|---|---|---|
| `asset_display_prefs_v1` | 現行 | `asset_display_prefs_v1`, `asset_management_display_mode_v1`, `asset_management_section_overrides_v1`, `asset_management_section_override_deleted_v1` |
| `asset_inflow_prefs_v1` | 現行 | `asset_inflow_prefs_v1`, `asset_expected_inflow_deleted_ids_v1`, `inflow_tombstone_gc_v1` |
| `account_balance_history` | 現行 | `asset_account_balance_history_v1` |
| `card_usage_policies` | 現行 | `asset_card_usage_policies_v1` |
| `category_budgets` | 現行 | `asset_category_budgets_v1` |
| `daily_todo` | 現行 | （ページ内で直接管理） |
| `debt_discipline_reconciled` | 現行 | `asset_debt_discipline_reconciled_v1` |
| `debt_payment_day_overrides` | 現行 | `asset_liability_debt_payment_day_overrides_v1` |
| `debt_payment_day_override_deleted` | 現行 | `debt_payment_day_override_deleted_v1` |
| `external_points_v1` | 現行 | `external_points_v1` |
| `main_account_id` | 現行 | `asset_management_main_account_id_v1` |
| `recurring_fixed_costs` | 現行 | `asset_recurring_fixed_costs_v1` |
| `recurring_fixed_costs_deleted` | 現行 | `recurring_fixed_costs_deleted_v1` |
| `recurring_income_suggestion_ignored` | 現行 | `asset_recurring_income_ignored_v1` |
| `recurring_suggestion_ignored` | 現行 | `asset_recurring_ignored_v1` |
| `revolving_credit_configs` | 現行 | `asset_revolving_credit_configs_v1` |
| `revolving_credit_configs_deleted` | 現行 | `revolving_credit_configs_deleted_v1` |
| `salary_amount` | 現行 | `asset_salary_amount_v1` |
| `salary_day` | 現行 | `asset_salary_day_v1` |
| `salary_reset_ack_cycle` | 現行 | `asset_salary_reset_ack_cycle_v1` |
| `subscription_audit_state` | 現行 | `asset_subscription_audit_state_v1`, `asset_subscription_audit_unconfirmed_v1` (v2 payload の unconfirmed) |
| `asset_medical_expense_entries_v1` | 現行 (#7027) | `asset_medical_expense_entries_v1` |
| `medical_expense_entries_deleted` | 現行 (#7027) | `asset_medical_expense_entries_deleted_v1` |
| `asset_creditor_contact_logs_v1` | 現行 (#7027) | `asset_creditor_contact_logs_v1` |
| `asset_spending_value_custom_entries_v1` | 現行 (#7027) | `asset_spending_value_custom_entries_v1` |
| `spending_value_custom_entries_deleted` | 現行 (#7027) | `asset_spending_value_custom_entries_deleted_v1` |
| `asset_spending_value_overrides_v1` | 現行 (#7027) | `asset_spending_value_overrides_v1` |
| `asset_auto_transfer_settings_v1` | 現行 (#7027) | `asset_auto_transfer_settings_v1` |
| `asset_debt_danger_settings_v1` | 現行 (#7027) | `asset_debt_danger_settings_v1` |
| `asset_payment_reminder_settings_v1` | 現行 (#7027) | `asset_payment_reminder_settings_v1` |
| `asset_minimum_safety_balance_v1` | 現行 (#7027) | `asset_minimum_safety_balance_v1` |
| `asset_safety_envelope_enabled_v1` | 現行 (#7027) | `asset_safety_envelope_enabled_v1` |
| `asset_safety_envelope_amount_v1` | 現行 (#7027) | `asset_safety_envelope_amount_v1` |
| `asset_suspended_debt_accounts_v1` | 現行 (#7027) | `asset_suspended_debt_accounts_v1` |
| `asset_lump_sum_requested_accounts_v1` | 現行 (#7027) | `asset_lump_sum_requested_accounts_v1` |
| `subscription_duplicate_ignored` | 現行 | `asset_subscription_duplicate_ignored_v1` |
| `watchlist_entries` | 現行 | `asset_watchlist_entries_v1` |
| `watchlist_entries_deleted` | 現行 | `watchlist_entries_deleted_v1` |
| `display_mode` | legacy（読みのみ） | 集約先: `asset_display_prefs_v1.mode` |
| `section_overrides` | legacy（読みのみ） | 集約先: `asset_display_prefs_v1.section_overrides` |
| `section_override_deleted` | legacy（読みのみ） | 集約先: `asset_display_prefs_v1.section_override_deleted` |
| `inflow_deleted_ids` | legacy（読みのみ） | 集約先: `asset_inflow_prefs_v1.deleted_ids` |
| `inflow_tombstone_gc` | legacy（読みのみ） | 集約先: `asset_inflow_prefs_v1.gc` |

## 第3表 専用サーバテーブル（資産関連）

| テーブル | 内容 | 主な所有者 |
|---|---|---|
| `asset_pref_mirror` | pref キー単位の汎用ミラー（第2表） | asset_management_page.dart ほか各 store |
| `asset_liability_monthly_states` | 月次ワークブック状態の payload（user_id + month_key） | asset_liability_repository.dart |
| `monthly_asset_reports` | 月次資産レポート | asset_liability_repository.dart |
| `asset_expected_inflow_items` | 入金予定の実体 | asset_expected_inflow_store.dart |
| `asset_month_end_balance_snapshots` | 月末残高スナップショット | asset_month_end 系 store |
| `asset_month_end_snapshot_settings` | 月末スナップショット設定 | 同上 |
| `asset_payroll_accounts` | 給与口座 | asset_payroll 系 store |
| `asset_payroll_balance_observations` | 給与残高の観測記録 | 同上 |
| `asset_payroll_balance_selections` | 給与残高の選択 | 同上 |
| `asset_payroll_balance_selection_history` | 給与残高選択の履歴 | 同上 |
| `asset_calendar_reflections` | 資産カレンダーの振り返り | asset_calendar 系 |
| `payslips` | 給与明細 | asset_payslip 系 |
| `subscriptions` | サブスクリプション | asset_subscription 系 |
| `cfo_assets` | CFO 資産 | cfo 系 |
| `cfo_daily_closings` | CFO 日次締め | 同上 |
| `asset_chat_messages / asset_chat_threads` | 資産チャットの履歴 | asset_chat_history_repository.dart |
| `asset_management_ai_analysis_history` | AI 分析履歴 | asset_management_ai_analysis_history_service.dart |
| `asset_liability_sync_audit_logs` | 同期監査ログ | asset_liability_sync_audit_log.dart |
| `display_mode_events` | 表示モード実験ログ（意図的にミラー対象外） | asset_management_display_mode_store.dart |

このほか資産ページは `salary_incomes` / `must_tasks` / `prison_rule_events` / `wealth_struggles` / `user_profiles` も参照する（主所有者は資産以外の機能）。

## 振る舞い（復元・削除・競合・再試行）

### 復元

- 起動時（boot）に `asset_pref_mirror` をユーザー単位でバッチ取得し、`pref_key` 索引でキャッシュする（`asset_pref_mirror_prefetch.dart`。個別取得の多発による `ERR_INSUFFICIENT_RESOURCES` 回避）。
- 既定の読みポリシーは「ローカル優先・ミラーはローカルが空のときだけ復元」（`asset_mirror_read_policy.dart`）。サーバ正本化（last-write-wins）は dart-define `ASSET_MIRROR_READS_AUTHORITATIVE` が OFF のため本番未適用。
- 表示モードと入金 tombstone は集約行（`asset_display_prefs_v1` / `asset_inflow_prefs_v1`）を優先し、無い場合のみ legacy 行を読む（`ASSET_LEGACY_PREF_READ_DISABLED` で legacy 読みを止められる）。

### 削除

- 削除は tombstone（削除 ID 集合）で伝播する。対象は5ドメイン: 入金予定削除、セクション上書き削除、支払日上書き削除、ウォッチリスト項目削除、リボ設定削除。いずれも対応する `*_deleted` ローカルキーとミラー行で往復し、GC 設定（`inflow_tombstone_gc_v1`、最大件数・最大日数）で肥大化を防ぐ。
- スカラ値（main_account_id）は tombstone 不要で、空値の upsert で未設定を伝播する。
- ローカルのみのキー（第1表で「ローカルのみ」のもの）は端末内の削除のみで、他端末へは伝播しない。

### 競合

- 集約ミラーの採否は `resolveMirrorRead`（last-write-wins、`updated_at` 比較・同時刻はローカル維持・ローカルの timestamp が無い legacy はミラー採用）が定義されているが、既定フラグ OFF のため本番は「ローカル優先（空なら復元）」で動作する。
- ウォッチリストとリボ設定は union マージ（additive）で復元し、削除は tombstone-aware に処理する（backfill による削除済みデータの復活防止）。
- 月次状態は `asset_monthly_state_pending_base_v1:{userId}:{monthKey}` に pending base を保持し、`asset_monthly_state_edit_merge.dart` で編集マージする。状態の更新時刻は `asset_liability_state_updated_at_v1`（月キーごとの ISO8601 マップ）で管理する。

### 再試行

- 未同期の変更は `asset_sync_dirty_keys_v1`（AssetSyncDirtyKeysStore）に記録され、再送対象になる。同期時刻は `asset_sync_timestamps_v1` に保持する。
- 同期の監査ログは `asset_liability_sync_audit_logs_v1`（最大50件）に残る。
- boot mirror の取得失敗と「サーバが空」の区別は #6849 の担当範囲（本棚卸しの対象外）。

## 親 #5334 の4問題と本棚卸しの対応

| 親の問題 | 関係するキー・機構 |
|---|---|
| 月次 snapshot の復元欠落 | `asset_liability_monthly_snapshots_v1` / `asset_liability_monthly_states` テーブル / #6848 |
| pref のローカル優先 | `asset_mirror_read_policy.dart`（LWW はフラグ OFF で未適用） / #6849・#6850 |
| boot mirror 取得失敗時の backfill 誤動作 | tombstone 5ドメイン + dirty keys / #6849 |
| 履歴 mirror の破壊的 upsert | `account_balance_history`（asset_account_balance_history_v1） / #6850 |

## #6850 での是正とローカルのみキーの切り分け

（2026-12-15 追記）

### 履歴ミラーの破壊的 upsert の是正

`account_balance_history` の書込（`_mirrorAssetBalanceHistory`）は、送信前に
サーバ現在値を `AssetAccountBalanceHistoryStore.loadAllForMirrorUpload` で
ローカルへ和集合マージしてから全量 upsert するよう変更した。部分的な
ローカル履歴（復元マージ前・復元失敗時）でもサーバにしか無い月・口座は
消えず、競合する口座はローカル優先（mergeRemote と同じ規約）、保持期間は
最新13ヶ月で揃う。サーバ値の取得に失敗した場合は upsert 自体を行わない。

### ローカルのみキー（第1表）の切り分け

対象10種別（返済日・支払済・金利・原資・入金・固定費・サブスク・投資・
履歴・予算）はすべてサーバ永続化済みとなった。第1表で「ローカルのみ」の
キーは性質で切り分け、以下のとおり扱う。

- 端末専用として維持（同期対象外が正しい）: 同期台帳・監査ログ・試行記録・
  端末ごとの UX 状態 — `asset_sync_dirty_keys_v1`、
  `asset_sync_timestamps_v1`、`asset_auto_transfer_audit_log_v1`、
  `asset_ai_summary_last_attempt_v1`、`asset_payment_reminder_delivered_v1`、
  `asset_alert_dismissed_ids_v1`、`asset_salary_inflow_prompt_dismissed_v1`、
  `asset_management_display_restore_declined_v1`、
  `asset_management_display_mode_events_v1`（専用テーブルへ別途記録済）、
  `recurring_fixed_cost_tombstone_pending_v2_migrated`、
  `asset_monthly_state_pending_base_v1:{userId}:{monthKey}`（競合解決の作業状態）、
  `asset_recurring_income_template_deleted_ids_v1`（legacy 復活防止ガード）、
  `asset_chat_mask_money_amounts_v1`、`asset_tax_deduction_tools_enabled_v1`
  （端末の表示・機能トグル）。
- ユーザーデータ性があり将来の移行候補（本 Issue の対象10種別には含まれ
  ないため別 Issue で扱う）: `asset_medical_expense_entries_v1`（医療費控除）、
  `asset_suspended_debt_accounts_v1`（返済停止口座）、
  `asset_lump_sum_requested_accounts_v1`、`asset_creditor_contact_logs_v1`、
  `asset_spending_value_custom_entries_v1`、
  `asset_spending_value_overrides_v1`、`asset_auto_transfer_settings_v1`、
  `asset_debt_danger_settings_v1`、`asset_payment_reminder_settings_v1`、
  `asset_minimum_safety_balance_v1`、`asset_safety_envelope_amount_v1`、
  `asset_safety_envelope_enabled_v1`、
  `asset_subscription_audit_unconfirmed_v1`（監査 state 本体は同期済みで
  未確認 tombstone のみローカル）。

## #7027 での移行 (2026-12-19 追記)

#6850 のフォローアップとして、上記「ユーザーデータ性があり将来の移行候補」
の全キーを `asset_pref_mirror` へ移行した。

- リスト型 (医療費明細・債権者連絡ログ・支出カスタム分類): 和集合マージ
  (同一 id はローカル優先)。書込は送信前にサーバ現在値をマージしてから
  upsert し、取得失敗時は upsert しない (#6850 の非破壊原則)。
  削除導線のある医療費明細・支出カスタム分類は削除トゥームストーン
  (`medical_expense_entries_deleted` / `spending_value_custom_entries_deleted`)
  を併用する。債権者連絡ログは追記専用 (削除 API 無し) のため不要。
- 支出価値の手動上書き: キー和集合・ローカル優先 (削除導線なし)。
- ID 集合 (返済停止・一括依頼): 和集合マージ (追加のみの UI)。
- 設定値・スカラ (自動振替・危険度・リマインダー・最低安全残高・
  エンベロープ): ローカル未設定の端末だけサーバ値を採用し、サーバ行が
  無ければローカルをバックフィルする安全側復元 (メイン口座と同じ)。
- `asset_subscription_audit_unconfirmed_v1` は `subscription_audit_state`
  の v2 payload に既に含まれて往復していたため追加移行なし。

## #6851 legacy 移行 preview と conflict 保存

（2026-12-19 追記）

所有者不明 legacy ローカルデータは確認なしにアップロードしないため、
`lib/services/asset_legacy_migration_preview.dart` に移行 preview と
conflict 保存を追加した。

- preview (`AssetLegacyMigrationPlanner.buildPreview`): ローカル値と
  サーバ snapshot をキー単位で localOnly / serverOnly / identical /
  conflict に分類する。表示は
  `lib/widgets/asset_legacy_migration_preview_card.dart`
  (`AssetLegacyMigrationPreviewCard`) が担う。
- conflict 保存: 競合キーは移行前にローカルとサーバの両値を verbatim で
  `asset_legacy_migration_conflicts_v1`（端末ローカルのみ・アップロード
  しない）に保存する。マージ値は再帰 union（ローカル優先、サーバのみの
  エントリは保持）で、#6850 の非破壊マージと同じ規約。
- ガード: 未確認・ログアウト（所有者なし）・account-switch
  （preview の所有者と現在ユーザーが異なる）・サーバ取得失敗
  （offline を空サーバと誤認しない fail-closed）では移行をブロックする。
- シナリオテスト: `test/services/asset_legacy_migration_scenario_test.dart`
  が端末A/B・端末A/B競合・offline・logout/account-switch を、
  `test/services/asset_legacy_migration_preview_test.dart` と
  `test/widgets/asset_legacy_migration_preview_card_test.dart` が
  分類・ガード・表示を検証する。

ページ組み込み（2026-12-20 追記）: 資産管理ページ本体へ preview
表示を組み込んだ。対象キーの列挙と snapshot の受け渡しは
`lib/services/asset_legacy_migration_page_loader.dart`
（`AssetLegacyMigrationTargets` が local prefs キーと mirror
pref_key の対応を列挙し、起動時 prefetch の全行をサーバ snapshot
として planner へ渡す）が担い、ページは「診断・設定」グループ内に
端末のみ / 競合がある場合だけ `AssetLegacyMigrationPreviewCard` を
表示する。確認時は Applier が conflict を保存してからマージ値を
ローカル prefs と `asset_pref_mirror` へ書き戻す。対象はローカル
保存形と mirror 値の JSON 形が一致する8キーに限る（所有者スコープ
付きのカテゴリ予算と、mirror payload 形が異なるサブスク監査は除外）。

残範囲: 実セッション（ログイン済み実機）でのページ組み込み確認のみ。

