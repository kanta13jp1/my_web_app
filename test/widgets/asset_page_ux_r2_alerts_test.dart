import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_recurring_tombstone_sync_service.dart';
import 'package:my_web_app/services/asset_sync_dirty_keys_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 資産管理ページ UI/UX 改善 第2ラウンド PR-B の widget 契約テスト。
/// - 上部バナー7枠が「要対応」カード1枚に集約され、初期折りたたみで、
///   展開すると各バナーの従来UIが出ること
/// - 要対応件数の定義が要約ストリップと「要対応」カードで一致すること
///   (期限超過＋宣言の未照合＋バナーの実件数)
/// - ①〜⑤の番号見出しが廃止され、新しいカード名になっていること
/// - ミニマムモードでは遷移先 (収支の記録) が非表示の間、月次フローの
///   優先ボタン「今月の収支入力へ進む」を出さないこと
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
    WidgetTester tester, {
    String? displayMode,
  }) async {
    if (displayMode != null) {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'asset_management_display_mode_v1': displayMode,
      });
    }
    await tester.binding.setSurfaceSize(const Size(1200, 3200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugCalendarNow: DateTime(2026, 7, 10),
          debugInitialAssetData: const <String, Map<String, double>>{
            '2026-07-10': <String, double>{
              '財布(現金)': 1000,
              '三井住友銀行大塚支店': 500000,
              'PayPay': -20000,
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

  Future<void> pumpPageFirstFrame(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 3200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: AssetManagementPage(
          debugCalendarNow: DateTime(2026, 7, 10),
          debugInitialAssetData: const <String, Map<String, double>>{
            '2026-07-10': <String, double>{
              '財布(現金)': 1000,
              '三井住友銀行大塚支店': 500000,
              'PayPay': -20000,
            },
          },
          debugInitialRecentFlows: const [],
        ),
      ),
    );
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('バナーは「要対応」カードに集約され、展開で従来UIが出て、件数が要約と一致する', (tester) async {
    await pumpPage(tester);

    // 支払原資未設定のバナーが立つ条件では「要対応」カードが出る。
    final card = find.byKey(const Key('asset_alerts_card'));
    expect(card, findsOneWidget);
    final tile = find.byKey(const Key('asset_alerts_card_tile'));
    expect(tile, findsOneWidget);

    // 初期は折りたたみ: バナー本体はツリーに無い。
    expect(
      find.byKey(const Key('asset_payment_source_missing_banner')),
      findsNothing,
    );

    // 件数の定義が要約ストリップとカードで一致する。
    final stripText = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const Key('asset_summary_alert_line')),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data ?? '')
        .join();
    final stripMatch = RegExp(r'要対応アラート: (\d+)件').firstMatch(stripText);
    expect(stripMatch, isNotNull, reason: stripText);
    final stripTotal = int.parse(stripMatch!.group(1)!);
    expect(stripText, contains('お知らせバナー'));
    final tileWidget = tester.widget<ExpansionTile>(tile);
    final titleText = (tileWidget.title as Text).data ?? '';
    expect(titleText, '要対応 $stripTotal件');

    // 展開すると支払原資未設定バナーの従来UIがそのまま出る。
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.byKey(const Key('asset_payment_source_missing_banner')),
      findsOneWidget,
    );
    expect(find.textContaining('支払原資口座が未設定の支払い'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('初回ロード中は要対応カードに未確定の件数を出さず、完了後に件数が出る', (tester) async {
    await pumpPageFirstFrame(tester);

    // 初回ロードが settle する前は、件数つきの見出しを出さない
    // (支払い済み情報が未着の間は期限超過が過大に出るため)。
    expect(find.textContaining(RegExp(r'要対応 \d+件')), findsNothing);
    // カード自体は操作 UI を含むためロード中も表示し、見出しは件数なし、
    // サブタイトルは読み込み表示になる。
    final tile = find.byKey(const Key('asset_alerts_card_tile'));
    expect(tile, findsOneWidget);
    final tileWidget = tester.widget<ExpansionTile>(tile);
    expect((tileWidget.title as Text).data, '要対応');
    expect((tileWidget.subtitle as Text).data, '資産データを読み込んでいます...');

    // 初回ロードを settle させると、従来どおり件数つきの見出しになる。
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.textContaining(RegExp(r'要対応 \d+件')), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('番号見出しは廃止され、新しいカード名とボード名になっている', (tester) async {
    await pumpPage(tester, displayMode: 'full');

    expect(find.text('①資産・②負債の全容把握'), findsNothing);
    expect(find.text('④収支の記録'), findsNothing);
    expect(find.text('③固定費をすべて把握'), findsNothing);
    expect(find.text('⑤必須タスク'), findsNothing);
    expect(find.text('資産/負債 管理ボード'), findsNothing);

    // 資産・負債カードの見出し (19px) と収支の記録カードの見出し。
    expect(
      find.byWidgetPredicate(
        (w) => w is Text && w.data == '資産・負債' && w.style?.fontSize == 19,
      ),
      findsOneWidget,
    );
    expect(find.text('収支の記録'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('ミニマムモードでは収支入力への優先ボタンを出さず、フルモードでは出す', (tester) async {
    await pumpPage(tester, displayMode: 'minimum');
    expect(
      find.byKey(const Key('asset_monthly_flow_priority_button')),
      findsNothing,
    );
    await unmount(tester);

    await pumpPage(tester, displayMode: 'full');
    expect(
      find.byKey(const Key('asset_monthly_flow_priority_button')),
      findsOneWidget,
    );
    await unmount(tester);
  });
}
