import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_recurring_tombstone_sync_service.dart';
import 'package:my_web_app/services/asset_sync_dirty_keys_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 資産管理ページ UI/UX 改善 第2ラウンドの widget 契約テスト。
/// - 管理ボードが3グループ (支払いと残高 / 明細と照合 / 履歴とレポート) に
///   分かれ、支払いと残高だけが初期展開、残り2つは初期折りたたみであること
/// - 畳まれたグループは展開すれば従来の内容に届くこと
/// - セクション検索から畳まれたグループ内の項目へ飛ぶと自動展開すること
/// - ①資産・②負債カードのスナップショットパネルから合計3タイルが外れ、
///   純資産の前回比だけが残ること (合計は要約ストリップへ一本化)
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
    final yesterday = now.subtract(const Duration(days: 1));
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugNow: now,
          debugInitialAssetData: <String, Map<String, double>>{
            DateFormat('yyyy-MM-dd').format(yesterday): const <String, double>{
              'テスト銀行': 280000,
              'テストカード': -500000,
            },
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

  testWidgets('board groups start with only payments expanded', (
    tester,
  ) async {
    await pumpPage(tester);

    final payments = find.byKey(const Key('asset_board_group_payments'));
    final details = find.byKey(const Key('asset_board_group_details'));
    final history = find.byKey(const Key('asset_board_group_history'));
    expect(payments, findsOneWidget);
    expect(details, findsOneWidget);
    expect(history, findsOneWidget);
    expect(tester.widget<ExpansionTile>(payments).initiallyExpanded, isTrue);
    expect(tester.widget<ExpansionTile>(details).initiallyExpanded, isFalse);
    expect(tester.widget<ExpansionTile>(history).initiallyExpanded, isFalse);

    final board = find.byKey(const Key('asset_liability_workbook_board'));
    // 初期展開の「支払いと残高」には概要チップが見える。
    expect(
      find.descendant(of: board, matching: find.text('手元現金')),
      findsOneWidget,
    );
    // 畳まれたグループの中身はツリーに無い。
    expect(
      find.descendant(of: board, matching: find.text('Supabase同期')),
      findsNothing,
    );
    expect(
      find.descendant(of: board, matching: find.text('AI資産管理アシスタント')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('expanding the details and history groups reveals their blocks',
      (tester) async {
    await pumpPage(tester);

    final board = find.byKey(const Key('asset_liability_workbook_board'));
    final details = find.byKey(const Key('asset_board_group_details'));
    await tester.ensureVisible(details);
    await tester.tap(details);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.descendant(of: board, matching: find.text('Supabase同期')),
      findsOneWidget,
    );

    final history = find.byKey(const Key('asset_board_group_history'));
    await tester.ensureVisible(history);
    await tester.tap(history);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.descendant(of: board, matching: find.text('AI資産管理アシスタント')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: board, matching: find.text('禁酒で借金完済チャレンジ')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'section search jump auto-expands the history group for month-end '
      'records', (tester) async {
    await pumpPage(tester);

    // 畳まれた状態では月末記録カードはツリーに無い。
    expect(find.text('月末の記録残高'), findsNothing);

    await tester.tap(
      find.byKey(const Key('asset_section_search_appbar_button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final entry = find.text('月末の残高記録');
    expect(entry, findsOneWidget);
    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));

    // 自動展開されて月末記録カードに届く。
    expect(find.text('月末の記録残高'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'snapshot panel drops the three total tiles and keeps the net-worth '
      'delta', (tester) async {
    await pumpPage(tester);

    final panel = find.byKey(const Key('asset_snapshot_panel'));
    expect(panel, findsOneWidget);
    // 合計3タイルは要約ストリップへ一本化したのでパネル内には出ない。
    expect(
      find.descendant(of: panel, matching: find.text('総資産')),
      findsNothing,
    );
    expect(
      find.descendant(of: panel, matching: find.text('総負債')),
      findsNothing,
    );
    expect(
      find.descendant(of: panel, matching: find.text('純資産')),
      findsNothing,
    );
    // 固有情報の前回比は残る (前日 -¥220,000 → 当日 -¥200,000 で +¥20,000)。
    expect(
      find.descendant(
        of: panel,
        matching: find.textContaining('純資産の前回比'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
