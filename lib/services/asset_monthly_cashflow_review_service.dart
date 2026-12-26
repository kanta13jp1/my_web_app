import '../models/asset_liability_workbook.dart';

/// 月次キャッシュフロー見直し (2026-12-26 ユーザー決定の反映) の純集計。
///
/// - 純資産目標 ¥10,000,000 と実績の月次推移。記録なし月は他月の実績から
///   推定値で補完するが、推定と明記し実績集計 (連続黒字・投資原資・
///   長期スパン実績) には一切含めない。実データが入れば推定は置き換わる。
/// - 月次収支が黒字3か月連続するまで外食禁止 (完了月のみで判定)。
/// - 毎月の黒字額は基本的に株式投資へ回す。
/// - 3か月/半年/1年/3年/5年/10年スパンで支出・黒字を見直す。
///
/// 金額は既存の月次スナップショットだけから deterministic に集計し、
/// 欠損月を 0 や前月値で埋めない。余剰残金の定義・集計には触れない
/// (上部表示が正。本サービスは支払予定の内訳整合の確認のみ行う)。
class AssetMonthlyReviewMonth {
  final String monthKey;
  final double? netWorth;
  final double? income;
  final double? expense;
  final double? scheduledPayment;
  final double? paidPayment;
  final double? unpaidPayment;
  final bool isCurrentMonth;
  final bool isFutureMonth;

  /// 他月の実績からの推定値 (記録なし月のみ)。実績ではない。
  final double? estimatedNetWorth;
  final double? estimatedIncome;
  final double? estimatedExpense;

  const AssetMonthlyReviewMonth({
    required this.monthKey,
    required this.netWorth,
    required this.income,
    required this.expense,
    required this.scheduledPayment,
    required this.paidPayment,
    required this.unpaidPayment,
    required this.isCurrentMonth,
    required this.isFutureMonth,
    this.estimatedNetWorth,
    this.estimatedIncome,
    this.estimatedExpense,
  });

  bool get hasRecord => netWorth != null || expense != null;

  bool get hasEstimate =>
      !hasRecord &&
      (estimatedNetWorth != null ||
          estimatedIncome != null ||
          estimatedExpense != null);

  double? get estimatedCashflow =>
      (estimatedIncome == null || estimatedExpense == null)
          ? null
          : estimatedIncome! - estimatedExpense!;

  /// 表示用純資産 (実績優先、なければ推定)。
  double? get displayNetWorth => netWorth ?? estimatedNetWorth;
  bool get isCompleted => !isCurrentMonth && !isFutureMonth;

  /// 黒字額 (収入 − 支出)。収入未追跡・記録なしは null。
  double? get cashflow =>
      (income == null || expense == null) ? null : income! - expense!;

  bool get isSurplus {
    final value = cashflow;
    return value != null && value >= 0;
  }

  int get month => int.tryParse(monthKey.split('-').last) ?? 0;
}

/// 長期スパンの見直し1行。
class AssetMonthlyReviewHorizon {
  final String label;
  final int months;

  /// 目標到達に必要な月平均黒字額。現在純資産が不明なら null。
  final double? requiredMonthlySurplus;

  /// 直近 [months] か月 (当月含む) のうち収入追跡済みの月数。
  final int trackedMonths;

  /// 直近 [months] か月の累計キャッシュフロー (追跡済み月のみ)。
  final double trackedCashflowTotal;

  /// 直近 [months] か月の追跡済み支出合計。
  final double trackedExpenseTotal;

  const AssetMonthlyReviewHorizon({
    required this.label,
    required this.months,
    required this.requiredMonthlySurplus,
    required this.trackedMonths,
    required this.trackedCashflowTotal,
    required this.trackedExpenseTotal,
  });

  double? get averageMonthlyCashflow =>
      trackedMonths == 0 ? null : trackedCashflowTotal / trackedMonths;
}

class AssetMonthlyCashflowReview {
  final int year;
  final double netWorthGoal;
  final List<AssetMonthlyReviewMonth> months;
  final List<AssetMonthlyReviewHorizon> horizons;

  /// カテゴリ別実支出 (当給料サイクル、金額降順)。
  final List<({String category, double amount})> categoryExpenses;

  const AssetMonthlyCashflowReview({
    required this.year,
    required this.netWorthGoal,
    required this.months,
    required this.horizons,
    required this.categoryExpenses,
  });

  List<AssetMonthlyReviewMonth> get recordedMonths =>
      months.where((m) => m.hasRecord).toList(growable: false);

  List<AssetMonthlyReviewMonth> get missingMonths => months
      .where((m) => !m.hasRecord && !m.isFutureMonth)
      .toList(growable: false);

  AssetMonthlyReviewMonth? get latestRecorded {
    final recorded = recordedMonths;
    return recorded.isEmpty ? null : recorded.last;
  }

  double? get latestNetWorth => latestRecorded?.netWorth;

  double? get remainingToGoal {
    final latest = latestNetWorth;
    return latest == null ? null : netWorthGoal - latest;
  }

  /// 完了月の直近から数えた連続黒字月数。
  ///
  /// 当月 (進行中) は数えない。赤字・収入未追跡・記録なしの月で途切れる。
  int get consecutiveSurplusMonths {
    var streak = 0;
    for (final month in months.reversed) {
      if (!month.isCompleted) continue;
      if (month.isSurplus) {
        streak += 1;
      } else {
        break;
      }
    }
    return streak;
  }

  bool get eatingOutUnlocked => consecutiveSurplusMonths >= 3;

  /// 年初来の黒字額合計 (完了月・追跡済み・黒字月のみ) = 株式投資へ回す原資。
  double get surplusToInvestmentYearToDate {
    var total = 0.0;
    for (final month in months) {
      if (month.isCompleted && month.isSurplus) {
        total += month.cashflow!;
      }
    }
    return total;
  }

  /// 直近の完了黒字月 (投資へ回す対象)。なければ null。
  AssetMonthlyReviewMonth? get latestCompletedSurplusMonth {
    for (final month in months.reversed) {
      if (month.isCompleted && month.isSurplus) return month;
    }
    return null;
  }

  AssetMonthlyReviewMonth? get currentMonth {
    for (final month in months) {
      if (month.isCurrentMonth) return month;
    }
    return null;
  }

  /// 当月の支払予定と (支払済 + 未払い) の差。整合していれば 0 付近。
  double? get currentPaymentConsistencyDiff {
    final current = currentMonth;
    if (current == null ||
        current.scheduledPayment == null ||
        current.paidPayment == null ||
        current.unpaidPayment == null) {
      return null;
    }
    return current.scheduledPayment! -
        (current.paidPayment! + current.unpaidPayment!);
  }
}

class AssetMonthlyCashflowReviewService {
  const AssetMonthlyCashflowReviewService();

  static const double defaultNetWorthGoal = 10000000;

  static const List<({String label, int months})> horizonSpans = [
    (label: '3か月', months: 3),
    (label: '半年', months: 6),
    (label: '1年', months: 12),
    (label: '3年', months: 36),
    (label: '5年', months: 60),
    (label: '10年', months: 120),
  ];

  AssetMonthlyCashflowReview build({
    required List<AssetLiabilityMonthlySnapshot> snapshots,
    AssetLiabilityMonthlySnapshot? currentMonthSnapshot,
    required DateTime asOf,
    Map<String, double> categoryExpenses = const {},
    double netWorthGoal = defaultNetWorthGoal,
  }) {
    final byKey = <String, AssetLiabilityMonthlySnapshot>{};
    for (final snapshot in snapshots) {
      final key = snapshot.monthKey.trim();
      if (key.isNotEmpty) byKey[key] = snapshot;
    }
    if (currentMonthSnapshot != null) {
      final key = currentMonthSnapshot.monthKey.trim().isEmpty
          ? _monthKey(asOf)
          : currentMonthSnapshot.monthKey.trim();
      byKey[key] = currentMonthSnapshot;
    }

    final currentKey = _monthKey(asOf);
    final rawMonths = <AssetMonthlyReviewMonth>[
      for (var month = 1; month <= 12; month++)
        _month(
          key: '${asOf.year}-${month.toString().padLeft(2, '0')}',
          snapshot: byKey['${asOf.year}-${month.toString().padLeft(2, '0')}'],
          currentKey: currentKey,
        ),
    ];
    final months = _withEstimates(rawMonths);

    final latestNetWorth = months
        .where((m) => m.netWorth != null)
        .map((m) => m.netWorth!)
        .lastOrNull;
    final remaining =
        latestNetWorth == null ? null : netWorthGoal - latestNetWorth;

    // 長期スパンは年をまたぐため、全スナップショットから追跡月を拾う。
    final allTracked = byKey.entries
        .where(
          (e) =>
              e.key.compareTo(currentKey) <= 0 &&
              e.value.monthlyReceivedIncomeTotal != null,
        )
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    final horizons = <AssetMonthlyReviewHorizon>[
      for (final span in horizonSpans)
        _horizon(span, allTracked, currentKey, remaining),
    ];

    final categories = categoryExpenses.entries
        .where((e) => e.value.isFinite && e.value > 0)
        .map((e) => (category: e.key, amount: e.value))
        .toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));

    return AssetMonthlyCashflowReview(
      year: asOf.year,
      netWorthGoal: netWorthGoal,
      months: months,
      horizons: horizons,
      categoryExpenses: categories,
    );
  }

  /// 記録なし月 (未来月除く) を他月の実績から推定補完する。
  ///
  /// 推定方法:
  /// - 純資産: 実績のある月の平均月次増減で、最も近い実績月から前後へ延長。
  ///   実績が1か月だけならその値を横置き。実績ゼロなら推定しない。
  /// - 収入・支出: 収入追跡済みの実績月の平均。
  /// 推定値は表示専用で、黒字判定・連続黒字・投資原資・実績平均には含めない。
  List<AssetMonthlyReviewMonth> _withEstimates(
    List<AssetMonthlyReviewMonth> raw,
  ) {
    final recorded = raw.where((m) => m.netWorth != null).toList();
    final tracked = raw.where((m) => m.cashflow != null).toList();
    if (recorded.isEmpty && tracked.isEmpty) return raw;

    double? averageDelta;
    if (recorded.length >= 2) {
      final first = recorded.first;
      final last = recorded.last;
      final span = last.month - first.month;
      if (span > 0) {
        averageDelta = (last.netWorth! - first.netWorth!) / span;
      }
    }
    double? average(List<double> values) =>
        values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;
    final estimatedIncome = average([for (final m in tracked) m.income!]);
    final estimatedExpense = average([for (final m in tracked) m.expense!]);

    return [
      for (final month in raw)
        if (month.hasRecord || month.isFutureMonth)
          month
        else
          AssetMonthlyReviewMonth(
            monthKey: month.monthKey,
            netWorth: null,
            income: null,
            expense: null,
            scheduledPayment: null,
            paidPayment: null,
            unpaidPayment: null,
            isCurrentMonth: month.isCurrentMonth,
            isFutureMonth: month.isFutureMonth,
            estimatedNetWorth: recorded.isEmpty
                ? null
                : _estimateNetWorth(month, recorded, averageDelta),
            estimatedIncome: estimatedIncome,
            estimatedExpense: estimatedExpense,
          ),
    ];
  }

  double _estimateNetWorth(
    AssetMonthlyReviewMonth month,
    List<AssetMonthlyReviewMonth> recorded,
    double? averageDelta,
  ) {
    // 最も近い実績月を起点にする。
    var nearest = recorded.first;
    for (final candidate in recorded) {
      if ((candidate.month - month.month).abs() <
          (nearest.month - month.month).abs()) {
        nearest = candidate;
      }
    }
    return nearest.netWorth! +
        (averageDelta ?? 0) * (month.month - nearest.month);
  }

  AssetMonthlyReviewMonth _month({
    required String key,
    required AssetLiabilityMonthlySnapshot? snapshot,
    required String currentKey,
  }) {
    return AssetMonthlyReviewMonth(
      monthKey: key,
      netWorth: snapshot?.netWorth,
      income: snapshot?.monthlyReceivedIncomeTotal,
      expense: snapshot?.monthlyPaidPaymentTotal,
      scheduledPayment: snapshot?.monthlyScheduledPaymentTotal,
      paidPayment: snapshot?.monthlyPaidPaymentTotal,
      unpaidPayment: snapshot?.monthlyUnpaidPaymentTotal,
      isCurrentMonth: key == currentKey,
      isFutureMonth: key.compareTo(currentKey) > 0,
    );
  }

  AssetMonthlyReviewHorizon _horizon(
    ({String label, int months}) span,
    List<MapEntry<String, AssetLiabilityMonthlySnapshot>> allTracked,
    String currentKey,
    double? remaining,
  ) {
    final current = DateTime.tryParse('$currentKey-01')!;
    final windowStart = _monthKey(
      DateTime(current.year, current.month - (span.months - 1)),
    );
    var tracked = 0;
    var cashflowTotal = 0.0;
    var expenseTotal = 0.0;
    for (final entry in allTracked) {
      if (entry.key.compareTo(windowStart) < 0) continue;
      tracked += 1;
      cashflowTotal += entry.value.monthlyReceivedIncomeTotal! -
          entry.value.monthlyPaidPaymentTotal;
      expenseTotal += entry.value.monthlyPaidPaymentTotal;
    }
    return AssetMonthlyReviewHorizon(
      label: span.label,
      months: span.months,
      requiredMonthlySurplus:
          remaining == null ? null : remaining / span.months,
      trackedMonths: tracked,
      trackedCashflowTotal: cashflowTotal,
      trackedExpenseTotal: expenseTotal,
    );
  }

  static String _monthKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';
}
