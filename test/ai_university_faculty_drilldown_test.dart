import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/ai_university_department_select_page.dart';
import 'package:my_web_app/pages/ai_university_faculty_select_page.dart';

/// Drill-down contract for Issue #6956 (AI University Faculty layer).
///
/// The tests run without a Supabase instance, so both pages fall back to
/// their built-in faculty/department lists. That exercises exactly the
/// user-visible contract of the faculty layer: the faculty list is shown
/// and tapping a faculty drills down to the department layer for that
/// faculty through the '/ai-university-department' named route, using the
/// same argument keys that lib/main.dart's route table consumes.
Widget _drillDownApp() {
  return MaterialApp(
    home: const AiUniversityFacultySelectPage(),
    onGenerateRoute: (settings) {
      if (settings.name == '/ai-university-department') {
        final args = settings.arguments as Map<String, dynamic>?;
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => AiUniversityDepartmentSelectPage(
            facultyCode: args?['faculty_code'] as String? ?? '',
            facultyName: args?['faculty_name'] as String? ?? '',
            facultyEmoji: args?['faculty_emoji'] as String? ?? '🎓',
          ),
        );
      }
      return null;
    },
  );
}

void main() {
  testWidgets('faculty layer lists the faculties', (tester) async {
    await tester.pumpWidget(_drillDownApp());
    await tester.pumpAndSettle();

    expect(find.text('🎓 AI大学 — 学部選択'), findsOneWidget);
    expect(find.text('AI 学部'), findsOneWidget);
    expect(find.text('クラウド学部'), findsOneWidget);
    expect(find.text('ハードウェア学部'), findsOneWidget);
  });

  testWidgets('tapping a faculty drills down to its departments',
      (tester) async {
    await tester.pumpWidget(_drillDownApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('AI 学部'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityDepartmentSelectPage), findsOneWidget);
    expect(find.text('AI大学 › AI 学部'), findsOneWidget);
    expect(find.text('LLM 学科'), findsOneWidget);
    expect(find.text('画像生成学科'), findsOneWidget);
  });

  testWidgets(
      'a different faculty drills down to its own departments '
      'and back returns to the faculty layer', (tester) async {
    await tester.pumpWidget(_drillDownApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('クラウド学部'));
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityDepartmentSelectPage), findsOneWidget);
    expect(find.text('AI大学 › クラウド学部'), findsOneWidget);
    expect(find.text('AWS 学科'), findsOneWidget);
    expect(find.text('LLM 学科'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(AiUniversityFacultySelectPage), findsOneWidget);
    expect(find.text('AI 学部'), findsOneWidget);
  });
}
