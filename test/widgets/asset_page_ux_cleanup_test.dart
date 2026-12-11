import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_recurring_tombstone_sync_service.dart';
import 'package:my_web_app/services/asset_sync_dirty_keys_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 資産管理ページの UI/UX 整理の widget 契約テスト。
/// - 最上部の要約ストリップが合計・目標までの距離・直近の支払い・
///   要対応アラート件数を出すこと
/// - 管理ボードの概要チップから合計3項目 (資産合計/負債合計/純資産) が
///   外れ、ボード固有のチップは残ること (重複表示の削減)
/// - 同期バナーと表示モード切替が「診断・設定」グループ (初期折りたたみ)
///   の中にあり、展開すれば従来どおり使えること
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

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime(2026, 12, 6);
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: now,
          debugInitialAssetData: <String, Map<String, double>>{
            DateFormat('yyyy-MM-dd').format(now): const <String, double>{
              'テスト銀行': 300000,
              'テストカード': -500000,
            },
          },
          debugInitialRecentFlows: const [],
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('summary strip shows totals and goal gap at the top', (
    tester,
  ) async {
    await pumpPage(tester);

    final strip = find.byKey(const Key('asset_summary_strip'));
    expect(strip, findsOneWidget);
    expect(
      find.descendant(of: strip, matching: find.text('総資産')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: strip, matching: find.text('¥300,000')),
      findsOneWidget,
    );
    // 負債合計は workbook の符号付き表記 (負債 = マイナス) に合わせる。
    expect(
      find.descendant(of: strip, matching: find.text('-¥500,000')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: strip, matching: find.text('-¥200,000')),
      findsOneWidget,
    );
    // 目標 (純資産1,000万円) までの距離 = 10,000,000 - (-200,000)。
    expect(
      find.descendant(of: strip, matching: find.text('あと ¥10,200,000')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('asset_summary_next_payment')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('asset_summary_alert_line')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('summary strip marks an estimated next payment as 推定', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime(2026, 12, 6);
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: now,
          debugInitialAssetData: <String, Map<String, double>>{
            DateFormat('yyyy-MM-dd').format(now): const <String, double>{
              'テスト銀行': 300000,
              // 手入力もリボ設定も無い消費者金融は残高×4%の推定額が
              // 「直近の支払い」に出る。推定であることを明示すること。
              'アコムカードローン': -100000,
            },
          },
          debugInitialRecentFlows: const [],
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    final nextPayment = find.byKey(const Key('asset_summary_next_payment'));
    expect(nextPayment, findsOneWidget);
    expect(
      find.descendant(
        of: nextPayment,
        matching: find.textContaining('アコムカードローン'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: nextPayment, matching: find.textContaining('（推定）')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('workbook board no longer duplicates the totals chips', (
    tester,
  ) async {
    await pumpPage(tester);

    final board = find.byKey(const Key('asset_liability_workbook_board'));
    expect(board, findsOneWidget);
    // 合計3項目は要約ストリップへ一本化したのでボード内には出ない。
    expect(
      find.descendant(of: board, matching: find.text('資産合計')),
      findsNothing,
    );
    expect(
      find.descendant(of: board, matching: find.text('負債合計')),
      findsNothing,
    );
    // ボード固有のチップは残る。
    expect(
      find.descendant(of: board, matching: find.text('手元現金')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'diagnostics group starts collapsed and expands to the sync banner '
      'and display mode switcher', (tester) async {
    await pumpPage(tester);

    final tile = find.byKey(const Key('asset_diagnostics_settings_group'));
    expect(tile, findsOneWidget);
    expect(find.text('診断・設定'), findsOneWidget);
    expect(tester.widget<ExpansionTile>(tile).initiallyExpanded, isFalse);
    // クイックジャンプは移動手段なので、折りたたみの外に常時表示で残る。
    expect(
      find.byKey(const Key('asset_quick_jump_monthlyFlow')),
      findsOneWidget,
    );

    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byKey(const Key('asset_sync_status_chip')), findsOneWidget);
    expect(
      find.byKey(const Key('asset_display_mode_minimum')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
