import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_recurring_tombstone_sync_service.dart';
import 'package:my_web_app/services/asset_sync_dirty_keys_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 資産管理ページ UI/UX 改善 第3ラウンド P6 の widget 契約テスト。
/// - 「現在の資産サマリー」パネルの純資産の前回比に、比較対象である
///   直前の記録日 (比較日) が併記されること。記録が空いている場合でも
///   「前回」がいつの記録か誤読されないことが目的。
/// - 記録が1日分のみの場合は前回比自体を出さない (従来どおり)。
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

  Future<void> pumpPage(
    WidgetTester tester,
    Map<String, Map<String, double>> assetData,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: DateTime(2026, 12, 6),
          debugInitialAssetData: assetData,
          debugInitialRecentFlows: const [],
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Finder deltaText(WidgetTester tester) {
    final panel = find.byKey(const Key('asset_snapshot_panel'));
    return find.descendant(
      of: panel,
      matching: find.textContaining('純資産の前回比'),
    );
  }

  testWidgets(
      'net-worth delta shows the previous record date when records are '
      'weeks apart', (tester) async {
    await pumpPage(tester, const <String, Map<String, double>>{
      // 前回記録は 16 日前。純資産 -¥220,000 → -¥200,000 で +¥20,000。
      '2026-11-20': <String, double>{'テスト銀行': 280000, 'テストカード': -500000},
      '2026-12-06': <String, double>{'テスト銀行': 300000, 'テストカード': -500000},
    });

    // 比較日 (直前の記録日) が併記され、差額も従来どおり出る。
    expect(deltaText(tester), findsOneWidget);
    expect(
      tester.widget<Text>(deltaText(tester)).data,
      '純資産の前回比（2026/11/20時点） +¥20,000',
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'net-worth delta shows the previous record date for consecutive '
      'days too', (tester) async {
    await pumpPage(tester, const <String, Map<String, double>>{
      '2026-12-05': <String, double>{'テスト銀行': 280000, 'テストカード': -500000},
      '2026-12-06': <String, double>{'テスト銀行': 300000, 'テストカード': -500000},
    });

    expect(deltaText(tester), findsOneWidget);
    expect(
      tester.widget<Text>(deltaText(tester)).data,
      '純資産の前回比（2026/12/05時点） +¥20,000',
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('no delta line when only one record date exists', (tester) async {
    await pumpPage(tester, const <String, Map<String, double>>{
      '2026-12-06': <String, double>{'テスト銀行': 300000, 'テストカード': -500000},
    });

    final panel = find.byKey(const Key('asset_snapshot_panel'));
    expect(panel, findsOneWidget);
    expect(deltaText(tester), findsNothing);
    expect(
      find.descendant(
        of: panel,
        matching: find.textContaining('合計はページ上部の「資産サマリー」で確認できます。'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
