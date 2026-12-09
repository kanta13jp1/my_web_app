import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/services/asset_liability_planning_service.dart';
import 'package:my_web_app/services/monthly_debt_repayment_monitor_service.dart';

void main() {
  const planner = AssetLiabilityPlanningService();
  const service = MonthlyDebtRepaymentMonitorService();
  final baseDate = DateTime(2026, 12, 9);

  AssetLiabilityWorkbook buildSampleWorkbook({
    required Map<String, double> snapshot,
    Map<String, double> payments = const <String, double>{},
    Set<String> paidAccountIds = const <String>{},
    Map<String, double> actualPaymentAmounts = const <String, double>{},
    Map<String, int> paymentDayOverrides = const <String, int>{},
  }) {
    return planner.buildWorkbook(
      latestSnapshot: snapshot,
      baseDate: baseDate,
      monthlyPaymentOverrides: payments,
      paymentDayOverrides: paymentDayOverrides,
      paidAccountNames: paidAccountIds,
      actualPaymentAmounts: actualPaymentAmounts,
    );
  }

  group('MonthlyDebtRepaymentMonitorService', () {
    test('summarises paid, unpaid, MoM delta, and no-new-debt streak', () {
      final workbook = buildSampleWorkbook(
        snapshot: const <String, double>{
          'main_bank': 300000,
          'loan_a': -500000,
          'loan_b': -300000,
        },
        payments: const <String, double>{'loan_a': 20000, 'loan_b': 15000},
        paidAccountIds: const <String>{'loan_a'},
        actualPaymentAmounts: const <String, double>{'loan_a': 22000},
        paymentDayOverrides: const <String, int>{'loan_a': 5, 'loan_b': 20},
      );
      final prior = <String, double>{
        for (final row in workbook.debtMasterRows)
          row.id: row.name == 'loan_a' ? 520000 : 310000,
      };
      final summary = service.build(
        workbook: workbook,
        priorBalancesByAccountId: prior,
        recentFlows: const <Map<String, dynamic>>[
          {
            'action_type': 'borrowing',
            'occurred_at': '2026-11-16T12:00:00+09:00',
          },
          {
            'action_type': 'expense',
            'occurred_at': '2026-12-08T12:00:00+09:00',
          },
        ],
        now: baseDate,
      );

      expect(summary.totalDebtCount, 2);
      expect(summary.paidDebtCount, 1);
      expect(summary.repaymentProgressRatio, 0.5);
      expect(summary.scheduledPaymentTotal, 35000);
      expect(summary.actualPaidTotal, 22000);
      expect(summary.unpaidPaymentTotal, 15000);
      expect(summary.overduePaymentCount, 0);
      expect(summary.totalDebtBalance, 800000);
      expect(summary.monthOverMonthDebtDelta, -30000);
      expect(summary.noNewDebtStreakDays, 23);
      expect(summary.status, MonthlyDebtMonitorStatus.inProgress);
    });

    test('flags balanceIncreasingAlert when total debt grows MoM', () {
      final workbook = buildSampleWorkbook(
        snapshot: const <String, double>{
          'main_bank': 300000,
          'loan_a': -550000,
        },
        payments: const <String, double>{'loan_a': 20000},
        paymentDayOverrides: const <String, int>{'loan_a': 20},
      );
      final prior = <String, double>{
        for (final row in workbook.debtMasterRows) row.id: 500000,
      };
      final summary = service.build(
        workbook: workbook,
        priorBalancesByAccountId: prior,
        now: baseDate,
      );

      expect(summary.monthOverMonthDebtDelta, 50000);
      expect(summary.noNewDebtStreakDays, isNull);
      expect(summary.status, MonthlyDebtMonitorStatus.balanceIncreasingAlert);
    });

    test('returns noDebt when no direct liabilities exist', () {
      final workbook = buildSampleWorkbook(
        snapshot: const <String, double>{'main_bank': 300000},
      );
      final summary = service.build(workbook: workbook, now: baseDate);

      expect(summary.totalDebtCount, 0);
      expect(summary.status, MonthlyDebtMonitorStatus.noDebt);
    });
  });
}
