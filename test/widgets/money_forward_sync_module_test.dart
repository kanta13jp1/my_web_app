import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_web_app/pages/money_forward_page.dart';
import 'package:my_web_app/pages/asset_management_page.dart';
import 'package:my_web_app/services/asset_management_display_mode_store.dart';
import 'package:my_web_app/widgets/money_forward_sync_module.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// #6874: MoneyForward 同期詳細のモジュール化と資産管理セクション統合、
/// 旧ページ退役の検証。未ログイン (currentUser == null) ではモジュールは
/// Edge Function を呼ばず、未連携ビュー (CSV インポート導線と手順) が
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
          '{"message":"Unexpected HTTP request during money forward test"}',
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

  test(
    'asset management exposes a moneyForwardSync section (standard tier)',
    () {
      expect(
        AssetManagementSectionId.moneyForwardSync.label,
        'MoneyForward同期詳細',
      );
      expect(
        AssetManagementSectionId.moneyForwardSync.storageId,
        'moneyForwardSync',
      );
      expect(
        AssetManagementSectionId.moneyForwardSync.defaultTier,
        AssetManagementSectionTier.standard,
      );
      expect(
        AssetManagementDisplayModeStore.isSectionVisible(
          section: AssetManagementSectionId.moneyForwardSync,
          mode: AssetManagementDisplayMode.standard,
          override: AssetManagementSectionVisibilityOverride.auto,
        ),
        isTrue,
      );
      expect(
        AssetManagementDisplayModeStore.isSectionVisible(
          section: AssetManagementSectionId.moneyForwardSync,
          mode: AssetManagementDisplayMode.minimum,
          override: AssetManagementSectionVisibilityOverride.auto,
        ),
        isFalse,
      );
    },
  );

  testWidgets('retired page routes to the unified asset management surface', (
    tester,
  ) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox();
          },
        ),
      ),
    );
    final built = const MoneyForwardPage().build(captured);
    // 退役ページの実体は資産管理ページそのもの (従来の導線どおり)。
    expect(built, isA<AssetManagementPage>());
    final surface = built as AssetManagementPage;
    expect(surface.initialFocus, AssetManagementInitialFocus.assets);
    expect(surface.entryLabel, 'MoneyForward連携');
  });

  testWidgets('standalone module shows the disconnected CSV import view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var assetManagementOpened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MoneyForwardSyncModule(
            onOpenAssetManagement: () => assetManagementOpened = true,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(MoneyForwardSyncModule), findsOneWidget);
    // 未連携時の従来表示: 取り込み案内・CSV インポート導線・手順カード。
    expect(find.text('MoneyForward のデータを取り込む'), findsOneWidget);
    expect(find.text('CSVをインポートする'), findsOneWidget);
    expect(find.text('CSVエクスポートの手順'), findsOneWidget);
    // 連携前は口座/取引タブを出さない (従来挙動)。
    expect(find.text('口座・資産'), findsNothing);
    expect(find.text('取引履歴'), findsNothing);
    // 従来ページの「資産管理へ」導線はモジュールヘッダーに残る。
    expect(find.byTooltip('資産管理へ'), findsOneWidget);
    await tester.tap(find.byTooltip('資産管理へ'));
    expect(assetManagementOpened, isTrue);
    // 更新ボタンから状態確認を手動で開始できる。
    expect(find.byTooltip('更新'), findsOneWidget);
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
            child: MoneyForwardSyncModule(embedded: true),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(MoneyForwardSyncModule), findsOneWidget);
    expect(find.byTooltip('資産管理へ'), findsNothing);
    expect(find.text('MoneyForward のデータを取り込む'), findsOneWidget);
    expect(find.text('CSVをインポートする'), findsOneWidget);
  });

  testWidgets(
      'embedded module does not overflow at narrow width with '
      'large text', (tester) async {
    tester.view.physicalSize = const Size(280, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2.0)),
              child: const SizedBox(
                height: 560,
                child: MoneyForwardSyncModule(embedded: true),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(MoneyForwardSyncModule), findsOneWidget);
  });
}
