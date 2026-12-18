import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_web_app/pages/budget_financial_planner_page.dart';
import 'package:my_web_app/services/asset_management_display_mode_store.dart';
import 'package:my_web_app/widgets/budget_balance_card.dart';
import 'package:my_web_app/widgets/budget_planner_module.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// #6873: 予算プランナーのモジュール化と資産管理セクション統合の検証。
/// 未ログイン (currentUser == null) ではモジュールは Edge Function を
/// 呼ばず、空データの主要機能 (タブ・予算カテゴリ・シミュレーション) が
/// そのまま使えることを、実装詳細ではなく表示と操作で確認する。
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await Supabase.initialize(
      url: 'http://127.0.0.1:9999',
      publishableKey: 'test-publishable-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        return http.Response(
          '{"message":"Unexpected HTTP request during budget planner test"}',
          400,
          headers: const {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('asset management exposes a budgetPlanner section (standard tier)', () {
    expect(
      AssetManagementSectionId.budgetPlanner.label,
      '予算プランナー',
    );
    expect(
      AssetManagementSectionId.budgetPlanner.defaultTier,
      AssetManagementSectionTier.standard,
    );
    expect(
      AssetManagementDisplayModeStore.isSectionVisible(
        section: AssetManagementSectionId.budgetPlanner,
        mode: AssetManagementDisplayMode.standard,
        override: AssetManagementSectionVisibilityOverride.auto,
      ),
      isTrue,
    );
    expect(
      AssetManagementDisplayModeStore.isSectionVisible(
        section: AssetManagementSectionId.budgetPlanner,
        mode: AssetManagementDisplayMode.minimum,
        override: AssetManagementSectionVisibilityOverride.auto,
      ),
      isFalse,
    );
  });

  testWidgets('planner page hosts the module with all four tabs',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(home: BudgetFinancialPlannerPage()),
    );
    await tester.pump();

    expect(find.byType(BudgetPlannerModule), findsOneWidget);
    expect(find.text('概要'), findsOneWidget);
    expect(find.text('予算'), findsOneWidget);
    expect(find.text('AI節約'), findsOneWidget);
    expect(find.text('シミュレーション'), findsOneWidget);
    // 未ログイン・データ無しでも概要タブの空状態と記録追加導線が出る。
    expect(find.textContaining('のデータがありません'), findsOneWidget);
    expect(find.text('記録追加'), findsOneWidget);
    // 従来ページの「資産管理へ」導線はモジュールヘッダーに残る。
    expect(find.byTooltip('資産管理へ'), findsOneWidget);
  });

  testWidgets('budget tab lists categories with budget setting actions',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(home: BudgetFinancialPlannerPage()),
    );
    await tester.pump();

    await tester.tap(find.text('予算'));
    await tester.pumpAndSettle();

    expect(find.text('住居費'), findsOneWidget);
    expect(find.text('食費'), findsOneWidget);
    expect(find.text('交通費'), findsOneWidget);
    expect(find.text('予算設定'), findsWidgets);
  });

  testWidgets('simulation tab runs the compound simulation and hides FAB',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(home: BudgetFinancialPlannerPage()),
    );
    await tester.pump();

    await tester.tap(find.text('シミュレーション'));
    await tester.pumpAndSettle();

    expect(find.byType(BudgetBalanceCard), findsOneWidget);
    expect(find.text('資産形成シミュレーション'), findsOneWidget);
    // シミュレーションタブでは記録追加 FAB を出さない (従来挙動)。
    expect(find.text('記録追加'), findsNothing);

    await tester.ensureVisible(find.text('シミュレーション実行'));
    await tester.tap(find.text('シミュレーション実行'));
    await tester.pumpAndSettle();

    // 既定値 (初期 100万円 / 月3万円 / 年利5% / 20年) の試算結果が出る。
    expect(find.text('20年後の資産額'), findsOneWidget);
  });

  testWidgets(
      'embedded module does not overflow at narrow width with '
      'large text', (tester) async {
    // CI のブラウザ回帰 (asset_ai_current_input_scenarios) が資産管理を
    // 狭幅・大文字で描画したとき、KPI カードのラベル行が overflow した
    // 失敗の再発防止。例外なく描画できることを確認する。
    tester.view.physicalSize = const Size(280, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2.0),
              ),
              child: const SizedBox(
                height: 560,
                child: BudgetPlannerModule(embedded: true),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(BudgetPlannerModule), findsOneWidget);
  });

  testWidgets(
      'embedded module renders inside a bounded host without the '
      'asset-management shortcut', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 560,
            child: BudgetPlannerModule(embedded: true),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(BudgetPlannerModule), findsOneWidget);
    expect(find.text('シミュレーション'), findsOneWidget);
    expect(find.byTooltip('資産管理へ'), findsNothing);
    expect(find.textContaining('のデータがありません'), findsOneWidget);
  });
}
