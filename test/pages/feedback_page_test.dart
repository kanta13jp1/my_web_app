import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/feedback_page.dart';

void main() {
  testWidgets(
    'shows login banner and friendly snackbar when unauthenticated user submits',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          routes: <String, WidgetBuilder>{
            '/login': (_) => const Scaffold(body: Text('ログイン画面')),
          },
          home: const FeedbackPage(
            isAuthenticatedOverride: false,
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('feedback_login_banner')), findsOneWidget);
      expect(find.text('ログインする'), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField),
        'テストのご意見内容です。',
      );
      await tester.ensureVisible(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pump();

      expect(find.textContaining('Exception:'), findsNothing);
      expect(
        find.text('ご意見・ご要望の送信にはログインが必要です。'),
        findsWidgets,
      );
    },
  );
}
