import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/guitar_practice_monitor_service.dart';

void main() {
  group('GuitarPracticeMonitorService', () {
    final DateTime refUtc = DateTime.utc(2026, 12, 9, 4, 30); // 13:30 JST

    test(
      'computes JST streak, goal progress, and avoids recording double-count',
      () {
        const GuitarPracticeGoal goal = GuitarPracticeGoal(
          dailyTargetMinutes: 15,
          weeklyTargetDays: 5,
          currentSongTitle: 'ノクターン Op.9-2',
          targetBpm: 80,
        );
        final List<GuitarPracticeSession> sessions = <GuitarPracticeSession>[
          const GuitarPracticeSession(
            id: 's1',
            practicedOn: '2026-12-09',
            durationMinutes: 15,
            bpm: 80,
            songTitle: 'ノクターン Op.9-2',
            recordingId: 'rec-today',
          ),
          const GuitarPracticeSession(
            id: 's2',
            practicedOn: '2026-12-08',
            durationMinutes: 10,
          ),
        ];
        final List<Map<String, dynamic>> recordings = <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'rec-today',
            'duration_seconds': 120,
            'is_public': true,
            'plays': 4,
            'likes': 1,
            'created_at': '2026-12-09T04:00:00Z', // 13:00 JST
          },
          <String, dynamic>{
            'id': 'rec-old',
            'duration_seconds': 180,
            'is_public': true,
            'plays': 10,
            'likes': 0,
            'created_at': '2026-05-08T11:44:00Z', // 20:44 JST
          },
        ];

        final GuitarPracticeMonitorSummary summary =
            GuitarPracticeMonitorService.buildSummary(
              sessions: sessions,
              recordings: recordings,
              goal: goal,
              referenceNowUtc: refUtc,
            );

        expect(summary.todayDateKey, '2026-12-09');
        expect(summary.todayMinutes, 15);
        expect(summary.dailyGoalMet, isTrue);
        expect(summary.status, GuitarPracticeMonitorStatus.goalMet);
        expect(summary.streakDays, 2);
        expect(summary.weeklyPracticedDays, 2);
        expect(summary.totalPracticeMinutes, 28); // 15 + 10 + 3(old rec)
        expect(summary.totalRecordings, 2);
        expect(summary.publicRecordings, 2);
        expect(summary.totalPlays, 14);
        expect(summary.todayPublicClips, 1);
        expect(summary.latestRecordedDateKey, '2026-12-09');
      },
    );

    test(
      'marks notStartedToday and zero streak when only stale recording exists',
      () {
        const GuitarPracticeGoal goal = GuitarPracticeGoal();
        final List<Map<String, dynamic>> recordings = <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'rec-may',
            'duration_seconds': 96,
            'is_public': true,
            'plays': 22,
            'likes': 0,
            'created_at': '2026-05-08T11:44:14Z',
          },
        ];

        final GuitarPracticeMonitorSummary summary =
            GuitarPracticeMonitorService.buildSummary(
              sessions: const <GuitarPracticeSession>[],
              recordings: recordings,
              goal: goal,
              referenceNowUtc: refUtc,
            );

        expect(summary.todayMinutes, 0);
        expect(summary.dailyGoalMet, isFalse);
        expect(summary.status, GuitarPracticeMonitorStatus.notStartedToday);
        expect(summary.streakDays, 0);
        expect(summary.totalPracticeMinutes, 2);
        expect(summary.totalRecordings, 1);
        expect(summary.latestRecordedDateKey, '2026-05-08');
      },
    );

    test('counts inProgress when today practice is below target', () {
      const GuitarPracticeGoal goal = GuitarPracticeGoal(
        dailyTargetMinutes: 20,
      );
      final List<GuitarPracticeSession> sessions = <GuitarPracticeSession>[
        const GuitarPracticeSession(
          id: 's-partial',
          practicedOn: '2026-12-09',
          durationMinutes: 5,
        ),
      ];

      final GuitarPracticeMonitorSummary summary =
          GuitarPracticeMonitorService.buildSummary(
            sessions: sessions,
            recordings: const <Map<String, dynamic>>[],
            goal: goal,
            referenceNowUtc: refUtc,
          );

      expect(summary.todayMinutes, 5);
      expect(summary.dailyGoalMet, isFalse);
      expect(summary.status, GuitarPracticeMonitorStatus.inProgress);
      expect(summary.streakDays, 1);
      expect(summary.nextActionText, contains('あと 15 分'));
    });
  });
}
