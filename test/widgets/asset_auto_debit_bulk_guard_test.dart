import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_liability_monthly_state_store.dart';
import 'package:my_web_app/services/asset_recurring_tombstone_sync_service.dart';
import 'package:my_web_app/services/asset_salary_reset_marker_store.dart';
import 'package:my_web_app/services/asset_sync_dirty_keys_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> pumpPage(
  WidgetTester tester,
  List<AssetRecurringFixedCost> costs,
) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    AssetSalaryResetMarkerStore.prefsKey: '2026-05',
  });
  await const AssetLiabilityMonthlyStateStore().saveMonth(
    month: DateTime(2026, 5),
    state: const AssetLiabilityMonthlyState(paidAccountNames: {'gas_bill'}),
  );
  await tester.binding.setSurfaceSize(const Size(1200, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: AssetManagementPage(
        debugNow: DateTime(2026, 6, 20),
        debugInitialAssetData: const {
          '2026-06-20': {'現金': 100000, '合成カード': -10000},
        },
        debugInitialRecurringFixedCosts: costs,
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
  // 自動引落確認カードは上部バナーの「要対応」カード (初期折りたたみ)
  // へ集約された。復元完了でカードが現れたら展開し、確認待ちの見出しが
  // ツリーに出るまで待つ。
  for (var attempt = 0; attempt < 40; attempt++) {
    if (find.textContaining('引落の確認待ち').evaluate().isNotEmpty) break;
    final tile = find.byKey(const Key('asset_alerts_card_tile'));
    if (tile.evaluate().isNotEmpty) {
      final controller = tester.widget<ExpansionTile>(tile).controller;
      if (controller != null && !controller.isExpanded) {
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        continue;
      }
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

const knownA = AssetRecurringFixedCost(
  id: 'synthetic_known_a',
  name: '確認対象KnownA',
  amount: 1000,
  paymentDay: 10,
  category: AssetRecurringFixedCostCategory.utility,
  sourceAccountId: '現金',
);
const knownB = AssetRecurringFixedCost(
  id: 'synthetic_known_b',
  name: '確認対象KnownB',
  amount: 2000,
  paymentDay: 11,
  category: AssetRecurringFixedCostCategory.utility,
  sourceAccountId: '現金',
);
const unknownA = AssetRecurringFixedCost(
  id: 'synthetic_unknown_a',
  name: '残高未確認UnknownA',
  amount: 1000,
  paymentDay: 12,
  category: AssetRecurringFixedCostCategory.utility,
  sourceAccountId: '合成カード',
);
const unknownB = AssetRecurringFixedCost(
  id: 'synthetic_unknown_b',
  name: '残高未確認UnknownB',
  amount: 2000,
  paymentDay: 13,
  category: AssetRecurringFixedCostCategory.utility,
  sourceAccountId: '合成カード',
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(
      url: 'http://127.0.0.1:9999',
      publishableKey: 'test-publishable-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });

  setUp(() {
    AssetSyncDirtyKeysStore.resetWriteLockForTest();
    AssetRecurringTombstoneSyncService.resetSharedForTest();
  });

  testWidgets('unknown credit limits remain individual confirmations',
      (tester) async {
    await pumpPage(tester, const [unknownA, unknownB]);
    // Boot restoration spans several asynchronous stores. Wait for the card,
    // without waiting for unrelated persistent page animations to settle.
    for (var attempt = 0; attempt < 20; attempt++) {
      if (find.textContaining('引落の確認待ち').evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      find.text('引落の確認待ち (2件)'),
      findsOneWidget,
      reason: find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .join(' / '),
    );
    expect(find.textContaining('件をまとめて引落済み'), findsNothing);
    expect(find.text('引落済み'), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('bulk count and confirmation exclude unresolved source rows',
      (tester) async {
    await pumpPage(tester, const [knownA, knownB, unknownA]);
    final bulk = find.text('警告のない2件をまとめて引落済み');
    expect(bulk, findsOneWidget);
    await tester.ensureVisible(bulk);
    await tester.tap(bulk);
    await tester.pump(const Duration(milliseconds: 400));
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.textContaining('確認対象KnownA')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.textContaining('確認対象KnownB')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('残高未確認UnknownA'),
      ),
      findsNothing,
    );
    await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
    await tester.pump(const Duration(milliseconds: 400));
    final saved = await const AssetLiabilityMonthlyStateStore()
        .loadMonth(DateTime(2026, 5));
    expect(saved.paidAccountNames, {'gas_bill'});
    expect(
      find.text('引落の確認待ち (3件)'),
      findsOneWidget,
      reason: find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .join(' / '),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
