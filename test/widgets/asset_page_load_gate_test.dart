import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_recurring_tombstone_sync_service.dart';
import 'package:my_web_app/services/asset_sync_dirty_keys_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 資産管理ページの初回ロードゲート (第3ラウンド監査 P1) の widget 契約テスト。
/// - 起動直後 (入力データが到着し切る前) は、要約ストリップと管理ボードの
///   概要チップ列が暫定値ではなくローディング表示になること
/// - 管理ボードの構造 (グループ・バナー・AI 節などの操作 UI) はロード中も
///   描画されること (ボード全体を差し替えると既存シナリオが壊れるため)
/// - 初回ロードが完了したら、従来どおり実値のストリップとチップが出ること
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
  }

  testWidgets(
      'load gate shows loading placeholders instead of provisional totals '
      'until the initial load completes', (tester) async {
    await pumpPage(tester);

    // 初回フレームでは debug データによりワークブック自体は構築できるが、
    // 起動時ロードが settle し切っていないため、合計はまだ出さない。
    expect(find.byKey(const Key('asset_summary_loading')), findsOneWidget);
    expect(find.byKey(const Key('asset_summary_strip')), findsNothing);
    expect(find.byKey(const Key('asset_board_loading')), findsOneWidget);
    // ボード構造はロード中も描画される (チップ列だけが差し替わる)。
    expect(
      find.byKey(const Key('asset_liability_workbook_board')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('asset_board_overview_chips')),
      findsNothing,
    );

    // 起動時ロードを settle させる (既存 UX テストと同じポンプ量)。
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.byKey(const Key('asset_summary_loading')), findsNothing);
    expect(find.byKey(const Key('asset_summary_strip')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('asset_summary_strip')),
        matching: find.text('¥300,000'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('asset_board_loading')), findsNothing);
    expect(
      find.byKey(const Key('asset_liability_workbook_board')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('asset_board_overview_chips')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
