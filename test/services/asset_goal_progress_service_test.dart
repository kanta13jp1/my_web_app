import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_goal_progress_service.dart';

void main() {
  const service = AssetGoalProgressService();

  group('AssetGoalProgressService — 日次系列の構築', () {
    test('forward-fills balances across days without records', () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'bank': 100000},
          '2026-01-04': {'bank': 130000},
        },
        endDate: DateTime(2026, 1, 5),
      );

      expect(progress.days, hasLength(5));
      expect(progress.days[1].totalAssets, 100000);
      expect(progress.days[2].totalAssets, 100000);
      expect(progress.days[4].totalAssets, 130000);
      expect(progress.hasEnoughData, isTrue);
    });

    test('an account contributes nothing before its first record', () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'bank': 100000},
          '2026-01-03': {'loan': -50000},
        },
        endDate: DateTime(2026, 1, 3),
      );

      expect(progress.days[0].totalLiabilities, 0);
      expect(progress.days[0].netWorth, 100000);
      expect(progress.days[2].totalLiabilities, 50000);
      expect(progress.days[2].netWorth, 50000);
    });

    test('liabilities are summed as magnitudes and net worth subtracts them',
        () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'bank': 300000, 'card': -120000},
        },
        endDate: DateTime(2026, 1, 1),
      );

      final day = progress.days.single;
      expect(day.totalAssets, 300000);
      expect(day.totalLiabilities, 120000);
      expect(day.netWorth, 180000);
    });

    test('an account flipping sign moves between assets and liabilities', () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'acct': 50000},
          '2026-01-03': {'acct': -20000},
        },
        endDate: DateTime(2026, 1, 3),
      );

      expect(progress.days[0].totalAssets, 50000);
      expect(progress.days[0].totalLiabilities, 0);
      expect(progress.days[2].totalAssets, 0);
      expect(progress.days[2].totalLiabilities, 20000);
    });

    test('zero balances count as neither asset nor liability', () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'bank': 0, 'loan': -100},
          '2026-01-02': {'bank': 0, 'loan': -100},
        },
      );

      expect(progress.days.first.totalAssets, 0);
      expect(progress.days.first.totalLiabilities, 100);
    });

    test('end date before the last record is clamped to the last record', () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'bank': 1},
          '2026-01-10': {'bank': 2},
        },
        endDate: DateTime(2026, 1, 3),
      );

      expect(progress.days, hasLength(10));
      expect(progress.latest!.totalAssets, 2);
    });
  });

  group('AssetGoalProgressService — 目標指標', () {
    test('computes remaining amount and progress ratio toward the goal', () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'bank': 2500000},
          '2026-01-02': {'bank': 2500000},
        },
      );

      expect(progress.remainingToGoal, 7500000);
      expect(progress.netWorthProgressRatio, closeTo(0.25, 1e-9));
    });

    test('negative net worth yields a negative ratio and larger remaining', () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'bank': 100000, 'loan': -300000},
          '2026-01-02': {'bank': 100000, 'loan': -300000},
        },
      );

      expect(progress.latest!.netWorth, -200000);
      expect(progress.netWorthProgressRatio, closeTo(-0.02, 1e-9));
      expect(progress.remainingToGoal, 10200000);
    });

    test('debt reduction is measured against the first day of the series', () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'loan': -200000},
          '2026-01-05': {'loan': -150000},
        },
        endDate: DateTime(2026, 1, 5),
      );

      expect(progress.debtBaseline, 200000);
      expect(progress.debtReductionRatio, closeTo(0.25, 1e-9));
    });

    test('debt growth yields a negative reduction ratio', () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'loan': -100000},
          '2026-01-02': {'loan': -120000},
        },
      );

      expect(progress.debtReductionRatio, closeTo(-0.2, 1e-9));
    });

    test('full repayment yields a 100% reduction, zero baseline yields null',
        () {
      final paidOff = service.build(
        dailyRecords: const {
          '2026-01-01': {'loan': -80000},
          '2026-01-02': {'loan': 0},
        },
      );
      expect(paidOff.debtReductionRatio, 1.0);

      final noDebtAtStart = service.build(
        dailyRecords: const {
          '2026-01-01': {'bank': 1000},
          '2026-01-02': {'bank': 1000, 'loan': -5000},
        },
      );
      expect(noDebtAtStart.debtReductionRatio, isNull);
    });

    test('previous day delta compares the last two days of the series', () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'bank': 100000},
          '2026-01-02': {'bank': 105000},
        },
      );

      expect(progress.previousDayNetWorthDelta, 5000);
    });
  });

  group('AssetGoalProgressService — 空・不足データ', () {
    test('empty records produce an empty progress', () {
      final progress = service.build(dailyRecords: const {});

      expect(progress.hasData, isFalse);
      expect(progress.hasEnoughData, isFalse);
      expect(progress.latest, isNull);
      expect(progress.remainingToGoal, isNull);
      expect(progress.netWorthProgressRatio, isNull);
      expect(progress.debtReductionRatio, isNull);
      expect(progress.previousDayNetWorthDelta, isNull);
    });

    test('a single record day is not enough data for a graph', () {
      final progress = service.build(
        dailyRecords: const {
          '2026-01-01': {'bank': 300000, 'card': -120000},
        },
        endDate: DateTime(2026, 1, 1),
      );

      expect(progress.hasData, isTrue);
      expect(progress.hasEnoughData, isFalse);
      expect(progress.previousDayNetWorthDelta, isNull);
      expect(progress.latest!.netWorth, 180000);
    });
  });

  group('AssetGoalProgressService — 表示期間', () {
    test('window slices the trailing days and keeps the latest day', () {
      final records = <String, Map<String, double>>{};
      final start = DateTime(2026, 1, 1);
      for (var i = 0; i < 100; i++) {
        final day = DateTime(start.year, start.month, start.day + i);
        final key = '${day.year.toString().padLeft(4, '0')}-'
            '${day.month.toString().padLeft(2, '0')}-'
            '${day.day.toString().padLeft(2, '0')}';
        records[key] = {'bank': 1000.0 + i};
      }
      final progress = service.build(dailyRecords: records);

      expect(progress.days, hasLength(100));
      expect(progress.window(AssetGoalProgressRange.all), hasLength(100));
      expect(progress.window(AssetGoalProgressRange.days180), hasLength(100));
      expect(progress.window(AssetGoalProgressRange.days90), hasLength(90));
      final last30 = progress.window(AssetGoalProgressRange.days30);
      expect(last30, hasLength(30));
      expect(last30.last.date, progress.days.last.date);
      // 切り出しても削減率の基準（初日）は全体系列のまま。
      expect(progress.debtBaseline, progress.days.first.totalLiabilities);
    });
  });
}
