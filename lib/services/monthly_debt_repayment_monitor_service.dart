import '../models/asset_liability_workbook.dart';

/// 今月の借金返済モニターの状態分類。
enum MonthlyDebtMonitorStatus {
  noDebt,
  completed,
  overdueAlert,
  balanceIncreasingAlert,
  inProgress,
}

/// `/asset-management` 用の「今月の借金返済モニター」集計結果。
///
/// 🔒 **開示境界を型で固定する**: 債権者名・金融機関名・口座ID・明細メモは
/// フィールドとして一切保持しない。
class MonthlyDebtRepaymentMonitorSummary {
  final int totalDebtCount;
  final int paidDebtCount;
  final double scheduledPaymentTotal;
  final double actualPaidTotal;
  final double unpaidPaymentTotal;
  final int overduePaymentCount;
  final double totalDebtBalance;
  final double? monthOverMonthDebtDelta;
  final int? noNewDebtStreakDays;
  final MonthlyDebtMonitorStatus status;

  const MonthlyDebtRepaymentMonitorSummary({
    required this.totalDebtCount,
    required this.paidDebtCount,
    required this.scheduledPaymentTotal,
    required this.actualPaidTotal,
    required this.unpaidPaymentTotal,
    required this.overduePaymentCount,
    required this.totalDebtBalance,
    required this.monthOverMonthDebtDelta,
    required this.noNewDebtStreakDays,
    required this.status,
  });

  double get repaymentProgressRatio => totalDebtCount > 0
      ? (paidDebtCount / totalDebtCount).clamp(0.0, 1.0)
      : 0.0;
}

/// ワークブックとフロー履歴から今月の借金返済進捗を決定論的に算出する純サービス。
class MonthlyDebtRepaymentMonitorService {
  const MonthlyDebtRepaymentMonitorService();

  MonthlyDebtRepaymentMonitorSummary build({
    required AssetLiabilityWorkbook workbook,
    Map<String, double> priorBalancesByAccountId = const <String, double>{},
    List<Map<String, dynamic>> recentFlows = const <Map<String, dynamic>>[],
    DateTime? now,
  }) {
    final debtRows = workbook.debtMasterRows
        .where(
          (row) =>
              row.balance < 0 &&
              row.isDirectCashflowTarget &&
              !row.includedInBillingAccount &&
              !workbook.scheduledExpenseAccountIds.contains(row.id) &&
              !row.fullPaymentEstimate,
        )
        .toList(growable: false);

    final totalDebtCount = debtRows.length;
    var paidDebtCount = 0;
    var scheduledPaymentTotal = 0.0;
    var actualPaidTotal = 0.0;
    var unpaidPaymentTotal = 0.0;
    var overduePaymentCount = 0;
    var totalDebtBalance = 0.0;

    for (final row in debtRows) {
      totalDebtBalance += row.balance.abs();
      scheduledPaymentTotal += row.scheduledPaymentAmount;
      if (row.paid) {
        paidDebtCount += 1;
        actualPaidTotal += row.effectivePaidPaymentAmount;
      } else {
        unpaidPaymentTotal += row.scheduledPaymentAmount;
        if (row.overdueDays > 0) {
          overduePaymentCount += 1;
        }
      }
    }

    double? monthOverMonthDebtDelta;
    if (debtRows.isNotEmpty &&
        debtRows.every((row) => priorBalancesByAccountId.containsKey(row.id))) {
      var priorTotal = 0.0;
      for (final row in debtRows) {
        priorTotal += (priorBalancesByAccountId[row.id] ?? 0).abs();
      }
      monthOverMonthDebtDelta = totalDebtBalance - priorTotal;
    }

    final noNewDebtStreakDays = computeNoNewDebtStreakDays(
      recentFlows: recentFlows,
      now: now ?? workbook.baseDate,
    );

    final MonthlyDebtMonitorStatus status;
    if (totalDebtCount == 0) {
      status = MonthlyDebtMonitorStatus.noDebt;
    } else if (overduePaymentCount > 0) {
      status = MonthlyDebtMonitorStatus.overdueAlert;
    } else if (monthOverMonthDebtDelta != null && monthOverMonthDebtDelta > 0) {
      status = MonthlyDebtMonitorStatus.balanceIncreasingAlert;
    } else if (paidDebtCount >= totalDebtCount && unpaidPaymentTotal <= 0) {
      status = MonthlyDebtMonitorStatus.completed;
    } else {
      status = MonthlyDebtMonitorStatus.inProgress;
    }

    return MonthlyDebtRepaymentMonitorSummary(
      totalDebtCount: totalDebtCount,
      paidDebtCount: paidDebtCount,
      scheduledPaymentTotal: scheduledPaymentTotal,
      actualPaidTotal: actualPaidTotal,
      unpaidPaymentTotal: unpaidPaymentTotal,
      overduePaymentCount: overduePaymentCount,
      totalDebtBalance: totalDebtBalance,
      monthOverMonthDebtDelta: monthOverMonthDebtDelta,
      noNewDebtStreakDays: noNewDebtStreakDays,
      status: status,
    );
  }

  /// 直近の `borrowing` フロー日からの経過日数（暦日）を返す。未確認時は `null`。
  int? computeNoNewDebtStreakDays({
    required List<Map<String, dynamic>> recentFlows,
    required DateTime now,
  }) {
    DateTime? latestBorrowingDate;
    for (final flow in recentFlows) {
      if (flow['action_type']?.toString() != 'borrowing') continue;
      final rawAt = flow['occurred_at']?.toString();
      if (rawAt == null || rawAt.isEmpty) continue;
      final parsed = DateTime.tryParse(rawAt)?.toLocal();
      if (parsed == null) continue;
      final localDay = DateTime(parsed.year, parsed.month, parsed.day);
      if (latestBorrowingDate == null ||
          localDay.isAfter(latestBorrowingDate)) {
        latestBorrowingDate = localDay;
      }
    }
    if (latestBorrowingDate == null) return null;
    final refDay = DateTime(now.year, now.month, now.day);
    final diff = refDay.difference(latestBorrowingDate).inDays;
    return diff < 0 ? 0 : diff;
  }
}
