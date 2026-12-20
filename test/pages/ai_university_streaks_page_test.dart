import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/ai_university_streaks_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://dummy.supabase.co',
      publishableKey: 'dummy',
    );
  });

  testWidgets(
    'shows guest banner with login action when signed out and remote fetch enabled',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          routes: {
            '/login': (_) => const Scaffold(body: Text('ログイン画面')),
          },
          home: const AiUniversityStreaksPage(),
        ),
      );
      await tester.pumpAndSettle();

      final banner =
          find.byKey(const Key('ai_university_streaks_guest_banner'));
      expect(banner, findsOneWidget);

      final loginBtn = find.descendant(
        of: banner,
        matching: find.text('ログイン'),
      );
      await tester.tap(loginBtn);
      await tester.pumpAndSettle();
      expect(find.text('ログイン画面'), findsOneWidget);
    },
  );

  testWidgets(
    'hides guest banner when skipRemoteFetch is true',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: AiUniversityStreaksPage(skipRemoteFetch: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('ai_university_streaks_guest_banner')),
        findsNothing,
      );
    },
  );
}
