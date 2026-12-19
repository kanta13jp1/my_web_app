import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/pillar_records_models.dart';

void main() {
  group('PillarRecordStatus', () {
    test('DB 値と相互変換できる', () {
      expect(PillarRecordStatus.done.dbValue, 'done');
      expect(PillarRecordStatus.notDone.dbValue, 'not_done');
      expect(PillarRecordStatus.fromDbValue('done'), PillarRecordStatus.done);
      expect(
        PillarRecordStatus.fromDbValue('not_done'),
        PillarRecordStatus.notDone,
      );
      // NULL や不明な値は未報告 (null) として扱う。
      expect(PillarRecordStatus.fromDbValue(null), isNull);
      expect(PillarRecordStatus.fromDbValue('unknown'), isNull);
    });
  });

  group('PillarDailyRecord.fromRow', () {
    test('行を変換し、status が無い行は未報告になる', () {
      final record = PillarDailyRecord.fromRow(<String, dynamic>{
        'record_date': '2026-12-19',
        'item_key': 'no_smoking',
        'pillar_no': 28,
        'status': null,
        'detail': <String, dynamic>{'smoked': false},
        'note': null,
        'source': 'claude_checkin',
      });
      expect(record.recordDate, DateTime(2026, 12, 19));
      expect(record.itemKey, 'no_smoking');
      expect(record.pillarNo, 28);
      expect(record.status, isNull);
      expect(record.detail['smoked'], isFalse);
    });
  });

  group('pillarStatusFor', () {
    test('done が1つでもあれば done', () {
      expect(
        pillarStatusFor(
          pillarNo: 99,
          statusByItemKey: const <String, PillarRecordStatus?>{
            'floor_zero': PillarRecordStatus.notDone,
            'unknown_bag': PillarRecordStatus.done,
          },
        ),
        PillarRecordStatus.done,
      );
    });

    test('done がなく not_done の報告があれば notDone', () {
      expect(
        pillarStatusFor(
          pillarNo: 99,
          statusByItemKey: const <String, PillarRecordStatus?>{
            'floor_zero': PillarRecordStatus.notDone,
            'unknown_bag': null,
          },
        ),
        PillarRecordStatus.notDone,
      );
    });

    test('報告が無ければ null (未報告)。未達と混同しない', () {
      expect(
        pillarStatusFor(
          pillarNo: 99,
          statusByItemKey: const <String, PillarRecordStatus?>{},
        ),
        isNull,
      );
      expect(
        pillarStatusFor(
          pillarNo: 28,
          statusByItemKey: const <String, PillarRecordStatus?>{
            'no_smoking': null,
          },
        ),
        isNull,
      );
    });

    test('第100柱は floor_zero と housework の副対応で判定する', () {
      expect(
        pillarStatusFor(
          pillarNo: 100,
          statusByItemKey: const <String, PillarRecordStatus?>{
            'housework': PillarRecordStatus.done,
          },
        ),
        PillarRecordStatus.done,
      );
    });
  });

  group('computeSmokingStreak', () {
    final today = DateTime(2026, 12, 19);

    test('報告が無ければ 0 日で最終報告日も無い', () {
      final streak = computeSmokingStreak(
        statusByDate: const <String, PillarRecordStatus?>{},
        today: today,
      );
      expect(streak.days, 0);
      expect(streak.lastReportedDate, isNull);
    });

    test('連続した done を最終報告日から数える', () {
      final streak = computeSmokingStreak(
        statusByDate: <String, PillarRecordStatus?>{
          '2026-12-19': PillarRecordStatus.done,
          '2026-12-18': PillarRecordStatus.done,
          '2026-12-17': PillarRecordStatus.done,
          '2026-12-16': PillarRecordStatus.notDone,
        },
        today: today,
      );
      expect(streak.days, 3);
      expect(streak.lastReportedDate, DateTime(2026, 12, 19));
    });

    test('未報告の日は連続を切り、推測で埋めない', () {
      final streak = computeSmokingStreak(
        statusByDate: <String, PillarRecordStatus?>{
          '2026-12-19': PillarRecordStatus.done,
          // 2026-12-18 は未報告 (キー自体が無い)。
          '2026-12-17': PillarRecordStatus.done,
        },
        today: today,
      );
      expect(streak.days, 1);
    });

    test('今日が未報告なら最終報告日時点の確定分を返す', () {
      final streak = computeSmokingStreak(
        statusByDate: <String, PillarRecordStatus?>{
          '2026-12-18': PillarRecordStatus.done,
          '2026-12-17': PillarRecordStatus.done,
        },
        today: today,
      );
      expect(streak.days, 2);
      expect(streak.lastReportedDate, DateTime(2026, 12, 18));
    });

    test('最終報告日が not_done なら 0 日', () {
      final streak = computeSmokingStreak(
        statusByDate: <String, PillarRecordStatus?>{
          '2026-12-19': PillarRecordStatus.notDone,
          '2026-12-18': PillarRecordStatus.done,
        },
        today: today,
      );
      expect(streak.days, 0);
      expect(streak.lastReportedDate, DateTime(2026, 12, 19));
    });
  });

  group('summarizePillars', () {
    test('未報告の日を実施日数に数えない', () {
      final summaries = summarizePillars(
        records: <PillarDailyRecord>[
          PillarDailyRecord(
            recordDate: DateTime(2026, 12, 19),
            itemKey: 'floor_zero',
            pillarNo: 99,
            status: PillarRecordStatus.done,
          ),
          PillarDailyRecord(
            recordDate: DateTime(2026, 12, 18),
            itemKey: 'floor_zero',
            pillarNo: 99,
            status: PillarRecordStatus.notDone,
          ),
        ],
        today: DateTime(2026, 12, 19),
        days: 7,
      );
      final pillar99 = summaries.singleWhere((s) => s.pillarNo == 99);
      expect(pillar99.doneDays, 1);
      expect(pillar99.notDoneDays, 1);
      expect(pillar99.unreportedDays, 5);
    });
  });
}
