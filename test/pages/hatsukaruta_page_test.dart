import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/hatsukaruta_page.dart';

void main() {
  testWidgets('shows a usable non-web fallback at narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: HatsukarutaPage()));
    expect(find.text('はつかるた'), findsOneWidget);
    expect(
      find.text('はつかるたはWeb版のmy_web_appで利用できます。'),
      findsOneWidget,
    );
    expect(find.byTooltip('ゲームを別タブで開く'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('route, catalog and self-hosted asset stay connected', () {
    final main = File('lib/main.dart').readAsStringSync();
    final catalog = File('lib/data/home_tool_catalog.dart').readAsStringSync();
    expect(main, contains("case '/hatsukaruta':"));
    expect(main, contains('const HatsukarutaPage()'));
    expect(catalog, contains("id: 'hatsukaruta'"));
    expect(File('web${HatsukarutaPage.assetPath}').existsSync(), isTrue);
    final page =
        File('web${HatsukarutaPage.assetPath}').readAsStringSync();
    expect(page, contains('はつかるた'));
    expect(page, contains('muse-games-score.js'));
    expect(page, contains('MuseGames'));
    expect(page, isNot(contains('localhost')));
  });
}
