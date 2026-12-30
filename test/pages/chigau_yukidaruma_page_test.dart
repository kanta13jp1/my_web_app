import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/chigau_yukidaruma_page.dart';

void main() {
  testWidgets('shows a usable non-web fallback at narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: ChigauYukidarumaPage()));
    expect(find.text('ちがうゆきだるま'), findsOneWidget);
    expect(find.text('ちがうゆきだるまはWeb版のmy_web_appで利用できます。'), findsOneWidget);
    expect(find.byTooltip('ゲームを別タブで開く'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('route, catalog and self-hosted asset stay connected', () {
    final main = File('lib/main.dart').readAsStringSync();
    final catalog = File('lib/data/home_tool_catalog.dart').readAsStringSync();
    expect(main, contains("case '/chigau-yukidaruma':"));
    expect(main, contains('const ChigauYukidarumaPage()'));
    expect(catalog, contains("id: 'chigau-yukidaruma'"));
    expect(File('web${ChigauYukidarumaPage.assetPath}').existsSync(), isTrue);
    final page =
        File('web${ChigauYukidarumaPage.assetPath}').readAsStringSync();
    expect(page, contains('ちがうゆきだるま'));
    expect(page, contains('muse-games-score.js'));
    expect(page, contains('MuseGames'));
    expect(page, isNot(contains('localhost')));
  });
}
