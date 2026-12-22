import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/pittari_stop_page.dart';

void main() {
  testWidgets('shows a usable non-web fallback at narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: PittariStopPage()));
    expect(find.text('ぴったりストップ'), findsOneWidget);
    expect(find.text('ぴったりストップはWeb版のmy_web_appで利用できます。'), findsOneWidget);
    expect(find.byTooltip('ゲームを別タブで開く'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('route, catalog and self-hosted asset stay connected', () {
    final main = File('lib/main.dart').readAsStringSync();
    final catalog = File('lib/data/home_tool_catalog.dart').readAsStringSync();
    expect(main, contains("case '/pittari-stop':"));
    expect(main, contains('const PittariStopPage()'));
    expect(catalog, contains("id: 'pittari-stop'"));
    expect(File('web${PittariStopPage.assetPath}').existsSync(), isTrue);
    final page = File('web${PittariStopPage.assetPath}').readAsStringSync();
    expect(page, contains('ぴったりストップ'));
    expect(page, contains('muse-games-score.js'));
    expect(page, contains('/games/common/muse-games-score.js'));
    expect(page, isNot(contains('../common/muse-games-score.js')));
    expect(page, contains('MuseGames'));
    expect(page, isNot(contains('localhost')));
  });
}
