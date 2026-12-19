import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/ai_university_content_page.dart';
import 'package:my_web_app/pages/ai_university_department_select_page.dart';
import 'package:my_web_app/pages/ai_university_provider_select_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Drill-down contract for Issue #6957 (AI University Department layer).
///
/// The tests run against a dummy Supabase instance with no signed-in user,
/// so the department page falls back to its built-in department lists and
/// the content page renders its empty state. That exercises exactly the
/// user-visible contract of the department layer: the department list for
/// the selected faculty is shown and tapping a department drills down to
/// the next layer for that department through the
/// '/ai-university-provider' named route (Issue #6958 inserted the
/// provider layer between department and content), using the same
/// argument keys that lib/main.dart's route table consumes.
Widget _departmentApp({
  required String facultyCode,
  required String facultyName,
}) {
  return MaterialApp(
    home: AiUniversityDepartmentSelectPage(
      facultyCode: facultyCode,
      facultyName: facultyName,
      facultyEmoji: '🎓',
    ),
    onGenerateRoute: (settings) {
      if (settings.name == '/ai-university-provider') {
        final args = settings.arguments as Map<String, dynamic>?;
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

  testWidgets('department layer lists the departments for the faculty',
      (tester) async {
    await tester.pumpWidget(
      _departmentApp(facultyCode: 'ai', facultyName: 'AI 学部'),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityDepartmentSelectPage), findsOneWidget);
    expect(find.text('AI大学 › AI 学部'), findsOneWidget);
    expect(find.text('LLM 学科'), findsOneWidget);
    expect(find.text('画像生成学科'), findsOneWidget);
    expect(find.text('動画生成学科'), findsOneWidget);
  });

  testWidgets('tapping a department drills down to its provider layer',
      (tester) async {
    await tester.pumpWidget(
      _departmentApp(facultyCode: 'ai', facultyName: 'AI 学部'),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('LLM 学科'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityProviderSelectPage), findsOneWidget);
    expect(find.text('AI大学 › AI 学部 › LLM 学科'), findsOneWidget);
    expect(find.text('OpenAI'), findsOneWidget);

    await tester.tap(find.text('OpenAI'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityContentPage), findsOneWidget);
    expect(find.text('OpenAI'), findsWidgets);
    expect(find.text('コンテンツなし'), findsOneWidget);
  });

  testWidgets(
      'a different faculty drills down to its own departments '
      'and back returns to the department layer', (tester) async {
    await tester.pumpWidget(
      _departmentApp(facultyCode: 'cloud', facultyName: 'クラウド学部'),
    );
    await tester.pumpAndSettle();

    expect(find.text('AI大学 › クラウド学部'), findsOneWidget);
    expect(find.text('AWS 学科'), findsOneWidget);
    expect(find.text('LLM 学科'), findsNothing);

    await tester.tap(find.text('AWS 学科'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityProviderSelectPage), findsOneWidget);
    expect(find.text('AI大学 › クラウド学部 › AWS 学科'), findsOneWidget);
    expect(find.text('Lambda'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityDepartmentSelectPage), findsOneWidget);
    expect(find.text('AWS 学科'), findsOneWidget);
  });
}
