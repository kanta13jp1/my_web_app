import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_recurring_tombstone_sync_service.dart';
import 'package:my_web_app/services/asset_sync_dirty_keys_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 資産ページ Round-3 P2 の widget 契約テスト。
///
/// 期限超過件数の定義統一: 振替元がショッピング枠 (カード原資) の
/// サブスクは planner の `row.overdue` フラグでは数えられないが、
/// アラートセンターには期限超過として出る。要約ストリップと
/// 「要対応」カードの期限超過件数はアラートセンターと一致すること。
///
/// 時計の固定: workbook の baseDate とアラートセンターの now は
/// `debugCalendarNow` ではなく `debugNow` (ページの `_now`) で決まる。
/// 両方を同じ日付に固定しないと、既定固定費のガス代 (支払日12日) が
/// 実時間の経過で期限超過に変わり、件数が日付依存で壊れる
/// (2026-12-13 に実際に発生した)。
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:9999',
      publishableKey: 'test-publishable-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
  });

  testWidgets('期限超過件数がアラートセンターと一致する (カード原資サブスクを含む)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 3200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugCalendarNow: DateTime(2026, 12, 9),
          debugNow: DateTime(2026, 12, 9),
          debugInitialAssetData: const <String, Map<String, double>>{
            '2026-12-09': <String, double>{
              '財布(現金)': 10000,
              'じぶん銀行': 50000,
              // 支払日26日 → サイクル内では 11/26 で期限超過 (未払い)。
              'アコムショッピング': -2000000,
            },
          },
          debugInitialRecentFlows: const [],
          debugInitialRecurringFixedCosts: const <AssetRecurringFixedCost>[
            // 振替元がアコムショッピング枠 (カード原資) のサブスク。
            // 12/5 期限・未払いでも planner の overdue フラグは立たない。
            AssetRecurringFixedCost(
              id: 'mf_sub',
              name: 'マネーフォワード',
              amount: 590,
              paymentDay: 5,
              category: AssetRecurringFixedCostCategory.subscription,
              sourceAccountId: 'acom_shopping',
            ),
          ],
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    // アラートセンター側の期限超過は 4 件 (アコムショッピング + 既定固定費の
    // 家賃・KDDI + マネーフォワード)。旧定義 (row.overdue フラグ) では
    // カード原資のマネーフォワードが落ちて 3 件だった。
    final stripText = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const Key('asset_summary_alert_line')),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data ?? '')
        .join();
    expect(stripText, contains('期限超過 4件'), reason: stripText);
    expect(stripText, isNot(contains('期限超過 3件')), reason: stripText);

    // 「要対応」カードの内訳も同じ件数を使う。
    final tile = find.byKey(const Key('asset_alerts_card_tile'));
    expect(tile, findsOneWidget);
    final tileWidget = tester.widget<ExpansionTile>(tile);
    final subtitleText = (tileWidget.subtitle as Text).data ?? '';
    expect(subtitleText, contains('期限超過 4件'), reason: subtitleText);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
}
