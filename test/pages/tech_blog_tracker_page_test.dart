import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_web_app/pages/tech_blog_tracker_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('ja');
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://dummy.supabase.co',
      publishableKey: 'dummy',
    );
  });

  testWidgets(
    'stops loading and shows guest banner with login navigation when signed out',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          routes: {
            '/login': (_) => const Scaffold(body: Text('ログイン画面')),
          },
          home: const TechBlogTrackerPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        find.byKey(const Key('tech_blog_tracker_guest_banner')),
        findsOneWidget,
      );

      final loginButton = find.descendant(
        of: find.byKey(const Key('tech_blog_tracker_guest_banner')),
        matching: find.text('ログイン'),
      );
      await tester.tap(loginButton);
      await tester.pumpAndSettle();

      expect(find.text('ログイン画面'), findsOneWidget);
    },
  );

  testWidgets(
    'applies dark theme inside Scaffold even under a light parent theme',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: const TechBlogTrackerPage(),
        ),
      );
      await tester.pumpAndSettle();

      final scaffoldElement = tester.element(find.byType(Scaffold));
      expect(Theme.of(scaffoldElement).brightness, Brightness.dark);
    },
  );
}
