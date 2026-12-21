import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/ai_university_badges_page.dart';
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
    'shows guest login prompt instead of false empty state when signed out',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          routes: {
            '/login': (_) => const Scaffold(body: Text('ログイン画面')),
          },
          home: const AiUniversityBadgesPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('ai_university_badges_guest_state')),
        findsOneWidget,
      );
      expect(find.text('バッジはまだありません'), findsNothing);

      await tester.tap(find.text('ログイン'));
      await tester.pumpAndSettle();
      expect(find.text('ログイン画面'), findsOneWidget);
    },
  );
}
