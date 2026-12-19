import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/ai_university_content_page.dart';
import 'package:my_web_app/pages/ai_university_provider_select_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Drill-down contract for Issue #6958 (AI University Provider layer).
///
/// The tests run against a dummy Supabase instance with no signed-in user,
/// so the provider page falls back to its built-in provider lists and
/// the content page renders its empty state. That exercises exactly the
/// user-visible contract of the provider layer: the provider list for
/// the selected department is shown and tapping a provider drills down
/// to the content layer for that provider through the
/// '/ai-university-content' named route, using the same argument keys
/// that lib/main.dart's route table consumes.
Widget _providerApp({
  required String facultyName,
  required String departmentCode,
  required String departmentName,
}) {
  return MaterialApp(
    home: AiUniversityProviderSelectPage(
      facultyCode: 'ai',
      facultyName: facultyName,
      facultyEmoji: '🎓',
      departmentCode: departmentCode,
      departmentName: departmentName,
      departmentEmoji: '📘',
    ),
    onGenerateRoute: (settings) {
      if (settings.name == '/ai-university-content') {
        final args = settings.arguments as Map<String, dynamic>?;
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => AiUniversityContentPage(
            facultyCode: args?['faculty_code'] as String?,
            facultyName: args?['faculty_name'] as String?,
            facultyEmoji: args?['faculty_emoji'] as String?,
            departmentCode: args?['department_code'] as String?,
            departmentName: args?['department_name'] as String?,
            departmentEmoji: args?['department_emoji'] as String?,
            providerCode: args?['provider_code'] as String?,
            providerName: args?['provider_name'] as String?,
          ),
        );
      }
      return null;
    },
  );
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://dummy.supabase.co',
      publishableKey: 'dummy',
    );
  });

  testWidgets('provider layer lists the providers for the department',
      (tester) async {
    await tester.pumpWidget(
      _providerApp(
        facultyName: 'AI 学部',
        departmentCode: 'llm',
        departmentName: 'LLM 学科',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityProviderSelectPage), findsOneWidget);
    expect(find.text('AI大学 › AI 学部 › LLM 学科'), findsOneWidget);
    expect(find.text('OpenAI'), findsOneWidget);
    expect(find.text('Anthropic'), findsOneWidget);
    expect(find.text('DeepSeek'), findsOneWidget);
  });

  testWidgets('tapping a provider drills down to its content layer',
      (tester) async {
    await tester.pumpWidget(
      _providerApp(
        facultyName: 'AI 学部',
        departmentCode: 'llm',
        departmentName: 'LLM 学科',
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('OpenAI'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityContentPage), findsOneWidget);
    expect(find.text('OpenAI'), findsWidgets);
    expect(find.text('コンテンツなし'), findsOneWidget);
  });

  testWidgets(
      'a different department drills down to its own providers '
      'and back returns to the provider layer', (tester) async {
    await tester.pumpWidget(
      _providerApp(
        facultyName: 'クラウド学部',
        departmentCode: 'aws',
        departmentName: 'AWS 学科',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AI大学 › クラウド学部 › AWS 学科'), findsOneWidget);
    expect(find.text('Lambda'), findsOneWidget);
    expect(find.text('OpenAI'), findsNothing);

    await tester.tap(find.text('Lambda'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityContentPage), findsOneWidget);
    expect(find.text('Lambda'), findsWidgets);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityProviderSelectPage), findsOneWidget);
    expect(find.text('Lambda'), findsOneWidget);
  });
}
