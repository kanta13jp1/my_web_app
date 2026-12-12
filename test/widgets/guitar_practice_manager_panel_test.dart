import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/guitar_practice_monitor_service.dart';
import 'package:my_web_app/widgets/guitar_practice_manager_panel.dart';

void main() {
  testWidgets(
    'displays empty/not-started monitor and submits logged practice',
    (final WidgetTester tester) async {
      GuitarPracticeLogInput? submitted;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: const Color(0xFF1A1A2E),
            body: SingleChildScrollView(
              child: GuitarPracticeManagerPanel(
                sessions: const <GuitarPracticeSession>[],
                recordings: const <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'r1',
                    'duration_seconds': 595,
                    'is_public': true,
                    'plays': 22,
                    'likes': 0,
                    'created_at': '2026-05-08T11:44:14Z',
                  },
                ],
                goal: const GuitarPracticeGoal(
                  dailyTargetMinutes: 15,
                  currentSongTitle: 'ルージュの伝言',
                  targetBpm: 92,
                ),
                isSaving: false,
                referenceNowUtc: DateTime.utc(2026, 12, 9, 4, 30),
                onLogSession: (final GuitarPracticeLogInput input) async {
                  submitted = input;
                  return true;
                },
                onDeleteSession: (final String _) async {},
                onSaveGoal: (final GuitarPracticeGoal _) async => true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('今日のギター練習モニター'), findsOneWidget);
      expect(find.text('本日未記録'), findsOneWidget);
      expect(find.text('0 / 15 分'), findsOneWidget);
      expect(find.textContaining('累計再生: 22回'), findsOneWidget);

      await tester.tap(find.text('30分'));
      await tester.pump();
      await tester.ensureVisible(find.text('練習を記録'));
      await tester.tap(find.text('練習を記録'));
      await tester.pump();

      expect(submitted, isNotNull);
      expect(submitted!.durationMinutes, 30);
      expect(submitted!.bpm, 92);
      expect(submitted!.songTitle, 'ルージュの伝言');
    },
  );

  testWidgets('shows goalMet badge and allows deleting session', (
    final WidgetTester tester,
  ) async {
    String? deletedId;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: const Color(0xFF1A1A2E),
          body: SingleChildScrollView(
            child: GuitarPracticeManagerPanel(
              sessions: const <GuitarPracticeSession>[
                GuitarPracticeSession(
                  id: 'sess-123',
                  practicedOn: '2026-12-09',
                  durationMinutes: 20,
                  bpm: 100,
                  songTitle: 'アルペジオ',
                ),
              ],
              recordings: const <Map<String, dynamic>>[],
              goal: const GuitarPracticeGoal(dailyTargetMinutes: 15),
              isSaving: false,
              referenceNowUtc: DateTime.utc(2026, 12, 9, 4, 30),
              onLogSession: (final GuitarPracticeLogInput _) async => true,
              onDeleteSession: (final String id) async {
                deletedId = id;
              },
              onSaveGoal: (final GuitarPracticeGoal _) async => true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('本日目標達成'), findsOneWidget);
    expect(find.text('20 / 15 分'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('練習ログを削除'));
    await tester.tap(find.byTooltip('練習ログを削除'));
    await tester.pump();

    expect(deletedId, 'sess-123');
  });
}
