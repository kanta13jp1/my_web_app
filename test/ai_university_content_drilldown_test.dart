import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/ai_university_content_page.dart';
import 'package:my_web_app/pages/ai_university_department_select_page.dart';
import 'package:my_web_app/pages/ai_university_faculty_select_page.dart';
import 'package:my_web_app/pages/ai_university_provider_select_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Drill-down contract for Issue #6959 (AI University Content layer).
///
/// The tests run against a dummy Supabase instance with no signed-in user,
/// so the faculty, department, and provider pages fall back to their
/// built-in lists and the content page renders its empty state. That
/// exercises exactly the user-visible contract of the content layer —
/// the fourth layer of the four-layer drill-down (faculty / department /
/// provider / content) split from #6768: the content layer for the
/// selected provider is shown with the provider as its title and the
/// four-layer breadcrumb, and the whole chain drills down consistently
/// from the faculty layer through the '/ai-university-department',
/// '/ai-university-provider', and '/ai-university-content' named routes,
/// using the same argument keys that lib/main.dart's route table
/// consumes.
Widget _contentApp({
  required String facultyName,
  required String departmentName,
  required String providerName,
}) {
  return MaterialApp(
    home: AiUniversityContentPage(
      facultyCode: 'ai',
      facultyName: facultyName,
      facultyEmoji: '🎓',
      departmentCode: 'llm',
      departmentName: departmentName,
      departmentEmoji: '📘',
      providerCode: providerName,
      providerName: providerName,
    ),
  );
}

Widget _fourLayerApp() {
  return MaterialApp(
    home: const AiUniversityFacultySelectPage(),
    onGenerateRoute: (settings) {
      final args = settings.arguments as Map<String, dynamic>?;
      if (settings.name == '/ai-university-department') {
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => AiUniversityDepartmentSelectPage(
            facultyCode: args?['faculty_code'] as String? ?? '',
            facultyName: args?['faculty_name'] as String? ?? '',
            facultyEmoji: args?['faculty_emoji'] as String? ?? '🎓',
          ),
        );
      }
      if (settings.name == '/ai-university-provider') {
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => AiUniversityProviderSelectPage(
            facultyCode: args?['faculty_code'] as String? ?? '',
            facultyName: args?['faculty_name'] as String? ?? '',
            facultyEmoji: args?['faculty_emoji'] as String? ?? '🎓',
            departmentCode: args?['department_code'] as String? ?? '',
            departmentName: args?['department_name'] as String? ?? '',
            departmentEmoji: args?['department_emoji'] as String? ?? '📘',
          ),
        );
      }
      if (settings.name == '/ai-university-content') {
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

  testWidgets('content layer shows the four-layer breadcrumb and title',
      (tester) async {
    await tester.pumpWidget(
      _contentApp(
        facultyName: 'AI 学部',
        departmentName: 'LLM 学科',
        providerName: 'OpenAI',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityContentPage), findsOneWidget);
    expect(find.text('AI大学 › AI 学部 › LLM 学科 › OpenAI'), findsOneWidget);
    expect(find.text('OpenAI'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('コンテンツなし'), findsOneWidget);
  });

  testWidgets('four layers drill down consistently from faculty to content',
      (tester) async {
    await tester.pumpWidget(_fourLayerApp());
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityFacultySelectPage), findsOneWidget);
    expect(find.text('AI 学部'), findsOneWidget);

    await tester.tap(find.text('AI 学部'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityDepartmentSelectPage), findsOneWidget);
    expect(find.text('AI大学 › AI 学部'), findsOneWidget);
    expect(find.text('LLM 学科'), findsOneWidget);

    await tester.tap(find.text('LLM 学科'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityProviderSelectPage), findsOneWidget);
    expect(find.text('AI大学 › AI 学部 › LLM 学科'), findsOneWidget);
    expect(find.text('OpenAI'), findsOneWidget);

    await tester.tap(find.text('OpenAI'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityContentPage), findsOneWidget);
    expect(find.text('AI大学 › AI 学部 › LLM 学科 › OpenAI'), findsOneWidget);
    expect(find.text('コンテンツなし'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityProviderSelectPage), findsOneWidget);
    expect(find.text('OpenAI'), findsOneWidget);
  });

  testWidgets(
      'a different faculty drills down through all four layers '
      'and back returns through the provider and department layers',
      (tester) async {
    await tester.pumpWidget(_fourLayerApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('クラウド学部'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityDepartmentSelectPage), findsOneWidget);
    expect(find.text('AI大学 › クラウド学部'), findsOneWidget);
    expect(find.text('AWS 学科'), findsOneWidget);
    expect(find.text('LLM 学科'), findsNothing);

    await tester.tap(find.text('AWS 学科'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityProviderSelectPage), findsOneWidget);
    expect(find.text('AI大学 › クラウド学部 › AWS 学科'), findsOneWidget);
    expect(find.text('Lambda'), findsOneWidget);
    expect(find.text('OpenAI'), findsNothing);

    await tester.tap(find.text('Lambda'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityContentPage), findsOneWidget);
    expect(find.text('AI大学 › クラウド学部 › AWS 学科 › Lambda'), findsOneWidget);
    expect(find.text('コンテンツなし'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityProviderSelectPage), findsOneWidget);
    expect(find.text('Lambda'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityDepartmentSelectPage), findsOneWidget);
    expect(find.text('AWS 学科'), findsOneWidget);
  });
}
