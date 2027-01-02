import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/games_hub_page.dart';

void main() {
  testWidgets('shows a usable non-web fallback at narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: GamesHubPage()));
    expect(find.text('まいにち1本ゲーム'), findsOneWidget);
    expect(find.text('まいにち1本ゲームはWeb版のmy_web_appで利用できます。'), findsOneWidget);
    expect(find.byTooltip('ゲーム一覧を別タブで開く'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('route and self-hosted hub asset stay connected', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains("case '/games':"));
    expect(main, contains('const GamesHubPage()'));
    expect(GamesHubPage.assetPath, '/games/index.html');
    expect(File('web${GamesHubPage.assetPath}').existsSync(), isTrue);
    final page = File('web${GamesHubPage.assetPath}').readAsStringSync();
    expect(page, contains('まいにち1本ゲーム'));
    expect(page, isNot(contains('localhost')));
    final surface = File(
      'lib/ui/features/games_hub/games_hub_surface_web.dart',
    ).readAsStringSync();
    expect(surface, contains("..src = '/games/index.html'"));
  });
}
