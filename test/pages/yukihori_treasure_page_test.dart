import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/yukihori_treasure_page.dart';

void main() {
  testWidgets('shows a usable non-web fallback at narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: YukihoriTreasurePage()));
    expect(find.text('ゆきほりトレジャー'), findsOneWidget);
    expect(find.text('ゆきほりトレジャーはWeb版のmy_web_appで利用できます。'), findsOneWidget);
    expect(find.byTooltip('ゲームを別タブで開く'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('route, catalog and self-hosted asset stay connected', () {
    final main = File('lib/main.dart').readAsStringSync();
    final catalog = File('lib/data/home_tool_catalog.dart').readAsStringSync();
    expect(main, contains("case '/yukihori-treasure':"));
    expect(main, contains('const YukihoriTreasurePage()'));
    expect(catalog, contains("id: 'yukihori-treasure'"));
    expect(File('web${YukihoriTreasurePage.assetPath}').existsSync(), isTrue);
    final page =
        File('web${YukihoriTreasurePage.assetPath}').readAsStringSync();
    expect(page, contains('ゆきほりトレジャー'));
    expect(page, contains('muse-games-score.js'));
    expect(page, contains('MuseGames'));
    expect(page, isNot(contains('localhost')));
  });
}
