import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/ai_university_content_page.dart';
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
    'loads public AI University content while signed out and supports search',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AiUniversityContentPage(
            publicLoader: () async => [
              {
                'provider': 'OpenAI',
                'category': 'overview',
                'title': 'GPT 基礎ガイド',
                'content': 'サンプル本文1',
                'published_at': '2026-12-20',
              },
              {
                'provider': 'Google',
                'category': 'overview',
                'title': 'Gemini 基礎ガイド',
                'content': 'サンプル本文2',
                'published_at': '2026-12-19',
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('GPT 基礎ガイド'), findsOneWidget);
      expect(find.text('Gemini 基礎ガイド'), findsOneWidget);
      expect(find.text('コンテンツなし'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Gemini');
      await tester.pumpAndSettle();

      expect(find.text('Gemini 基礎ガイド'), findsOneWidget);
      expect(find.text('GPT 基礎ガイド'), findsNothing);
    },
  );
}
