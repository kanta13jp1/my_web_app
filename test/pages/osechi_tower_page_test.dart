import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/osechi_tower_page.dart';

void main() {
  testWidgets('shows a usable non-web fallback at narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: OsechiTowerPage()));
    expect(find.text('おせちタワー'), findsOneWidget);
    expect(find.text('おせちタワーはWeb版のmy_web_appで利用できます。'), findsOneWidget);
    expect(find.byTooltip('ゲームを別タブで開く'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('route, catalog and self-hosted asset stay connected', () {
    final main = File('lib/main.dart').readAsStringSync();
    final catalog = File('lib/data/home_tool_catalog.dart').readAsStringSync();
    expect(main, contains("case '/osechi-tower':"));
    expect(main, contains('const OsechiTowerPage()'));
    expect(catalog, contains("id: 'osechi-tower'"));
    expect(File('web${OsechiTowerPage.assetPath}').existsSync(), isTrue);
    final page = File('web${OsechiTowerPage.assetPath}').readAsStringSync();
    expect(page, contains('おせちタワー'));
    expect(page, contains('muse-games-score.js'));
    expect(page, contains('MuseGames'));
    expect(page, isNot(contains('localhost')));
  });
}
