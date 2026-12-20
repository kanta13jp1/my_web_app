import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/public_guitar_gallery_page.dart';

void main() {
  testWidgets(
    'shows login prompt instead of empty state when unauthenticated',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          routes: <String, WidgetBuilder>{
            '/login': (_) => const Scaffold(body: Text('ログイン画面')),
            '/guitar-recording-studio': (_) =>
                const Scaffold(body: Text('ギタースタジオ画面')),
          },
          home: const PublicGuitarGalleryPage(
            isAuthenticatedOverride: false,
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('public_guitar_gallery_login_prompt')),
        findsOneWidget,
      );
      expect(find.text('まだ公開録音がありません'), findsNothing);
      expect(find.text('ログインする'), findsOneWidget);

      await tester.tap(find.text('ログインする'));
      await tester.pumpAndSettle();

      expect(find.text('ログイン画面'), findsOneWidget);
    },
  );
}
