import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_net_worth_panel_service.dart';
import 'package:my_web_app/widgets/asset_net_worth_panel_card.dart';

Widget _app(AssetNetWorthPanel panel) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 720,
            child: AssetNetWorthPanelCard(
              panel: panel,
              currencyFormatter: (value) => '¥${value.round()}',
            ),
          ),
        ),
      ),
    ),
  );
}

AssetNetWorthPanel _panel({
  double? netWorth,
  double? positiveAssetTotal,
  double? liabilityTotal,
}) {
  return AssetNetWorthPanel(
    netWorth: netWorth,
    positiveAssetTotal: positiveAssetTotal,
    liabilityTotal: liabilityTotal,
    monthKey: '2026-12',
    previousNetWorth: null,
    deltaAmount: null,
    deltaPercent: null,
    sparkline: const <AssetNetWorthPoint>[],
  );
}

void main() {
  testWidgets('shows the asset/liability ratio bar with share labels', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        _panel(
          netWorth: -7600000,
          positiveAssetTotal: 200000,
          liabilityTotal: 7800000,
        ),
      ),
    );

    expect(find.byKey(const Key('asset_net_worth_ratio_bar')), findsOneWidget);
    expect(
      find.byKey(const Key('asset_net_worth_asset_share')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('asset_net_worth_liability_share')),
      findsOneWidget,
    );
    // 構成比は資産合計と負債合計だけから求める (200,000 / 8,000,000 = 2.5%)。
    expect(find.text('資産 2.5%'), findsOneWidget);
    expect(find.text('負債 97.5%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('omits the ratio bar when both totals are zero', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(_panel(netWorth: 0, positiveAssetTotal: 0, liabilityTotal: 0)),
    );

    expect(find.byKey(const Key('asset_net_worth_panel_card')), findsOneWidget);
    expect(find.byKey(const Key('asset_net_worth_ratio_bar')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders nothing when the panel has no data', (tester) async {
    await tester.pumpWidget(_app(AssetNetWorthPanel.empty));

    expect(find.byKey(const Key('asset_net_worth_panel_card')), findsNothing);
    expect(find.byKey(const Key('asset_net_worth_ratio_bar')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
