import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/ai_presentation_builder_page.dart';

void main() {
  testWidgets(
    'shows login guidance and error when unauthenticated user taps generate',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          routes: <String, WidgetBuilder>{
            '/login': (_) => const Scaffold(body: Text('ログイン画面')),
          },
          home: const AiPresentationBuilderPage(
            isAuthenticatedOverride: false,
          ),
        ),
      );
      await tester.pump();

      expect(
        find.textContaining('スライド生成・履歴保存にはログインが必要です'),
        findsOneWidget,
      );
      expect(find.text('ログインする'), findsOneWidget);

      await tester.ensureVisible(find.text('AIでスライドを生成'));
      await tester.tap(find.text('AIでスライドを生成'));
      await tester.pump();

      expect(
        find.text('AIでスライドを生成するにはログインが必要です。'),
        findsWidgets,
      );
    },
  );
}
