import '../models/asset_liability_workbook.dart';

/// 月次キャッシュフロー見直し (2026-12-26 ユーザー決定の反映) の純集計。
///
/// - 純資産目標 ¥10,000,000 と実績の月次推移。記録なし月は
///   マネーフォワード連携口座の月末残高 (一部口座のみ) に、実績月との
///   差額を加える。MF値や基準月がなければ実績純資産を補間する。
///   いずれも範囲外は端の値を維持し、推定は表示にのみ使う。
/// - 完了月の純資産増減が実額で3か月連続して0以上なら外食解禁。
/// - 純資産増加合計を投資原資の目安とする。
/// - 長期スパンでは支払済返済等と返済後残りを集計する。
///
/// 金額は既存の月次スナップショットと、スナップショット収入が無い月への
/// 給与明細実額 (actualIncomeByMonth) から deterministic に集計し、
/// 欠損月を 0 や前月値で埋めない。余剰残金の定義・集計には触れない
/// (上部表示が正。本サービスは支払予定の内訳整合の確認のみ行う)。
///
/// 過去月スナップショットは給与明細の後登録で自動再構築されないため、
/// 明細だけ登録済みの月 (例: 2026年1〜4・9月) はスナップショットが無く、
/// 従来は収入まで推定で丸ごと置換されていた。収入実額がある月は収入を
/// 実額表示し、不足する月末残高・支払済返済等だけを推定補完する。
class AssetMonthlyReviewMonth {
  final String monthKey;
  final double? netWorth;
  final double? previousNetWorth;
  final double? income;
  final double? expense;
  final double? scheduledPayment;
  final double? paidPayment;
  final double? unpaidPayment;
  final bool isCurrentMonth;
  final bool isFutureMonth;

  /// 収入・支出を給料サイクルの実績から連携した当月行 (推定ではない)。
  final bool fromSalaryCycle;

  /// 純資産が月末記録ではなく現在値の当月行。
  final bool netWorthIsCurrentValue;

  /// 収入がスナップショットではなく給与明細実額から連携した行。
  final bool incomeFromPayslip;

  /// 他月の実績からの推定値 (不足項目のみ)。実績ではない。
  final double? estimatedNetWorth;
  final double? estimatedIncome;
  final double? estimatedExpense;

  /// [estimatedNetWorth] がMF月末残高+補間差額で推定された (true) か、
  /// 実績純資産の補間・端の値の維持にフォールバックした (false) か。
  final bool netWorthEstimateFromMoneyForward;

  const AssetMonthlyReviewMonth({
    required this.monthKey,
    required this.netWorth,
    this.previousNetWorth,
    required this.income,
    required this.expense,
    required this.scheduledPayment,
    required this.paidPayment,
    required this.unpaidPayment,
    required this.isCurrentMonth,
    required this.isFutureMonth,
    this.fromSalaryCycle = false,
    this.netWorthIsCurrentValue = false,
    this.incomeFromPayslip = false,
    this.estimatedNetWorth,
    this.estimatedIncome,
    this.estimatedExpense,
    this.netWorthEstimateFromMoneyForward = false,
  });

  bool get hasRecord => netWorth != null || expense != null || income != null;

  /// 不足している実データ項目の表示名。
  List<String> get missingFields => [
    if (netWorth == null) '月末残高',
    if (income == null) '収入',
    if (expense == null) '支払済返済等',
  ];

  /// 推定補完された項目が1つでもあるか (収入実額+他項目推定の混在月も含む)。
  bool get hasEstimate =>
      estimatedNetWorth != null ||
      estimatedIncome != null ||
      estimatedExpense != null;

  /// 推定を含む返済後残り (表示専用)。実額の [cashflow] があれば null。
  double? get estimatedCashflow {
    if (cashflow != null) return null;
    final incomeValue = income ?? estimatedIncome;
    final expenseValue = expense ?? estimatedExpense;
    if (incomeValue == null || expenseValue == null) return null;
    return incomeValue - expenseValue;
  }

  /// 表示用純資産 (実績優先、なければ推定)。
  double? get displayNetWorth => netWorth ?? estimatedNetWorth;
  bool get isCompleted => !isCurrentMonth && !isFutureMonth;

  /// 返済後残り (収入 − 支払済返済等)。生活費等を網羅しない。
  double? get cashflow =>
      (income == null || expense == null) ? null : income! - expense!;

  /// 完了月の純資産増減。前月・当月の月末実額がそろう場合のみ算出する。
  double? get netWorthChange {
    final previous = previousNetWorth;
    final current = netWorth;
    if (!isCompleted || previous == null || current == null) return null;
    return current - previous;
  }

  /// 未記録の生活支出・カード新規利用・利息・評価損益・記録範囲の変更等を
  /// 含む差額であり、実測支出ではない。実額が不足する場合は null。
  double? get adjustment {
    final change = netWorthChange;
    final remainder = cashflow;
    if (change == null || remainder == null) return null;
    return change - remainder;
  }

  bool get isSurplus {
    final value = netWorthChange;
    return value != null && value >= 0;
  }

  int get month => int.tryParse(monthKey.split('-').last) ?? 0;
}

/// 長期スパンの見直し1行。
class AssetMonthlyReviewHorizon {
  final String label;
  final int months;

  /// 目標到達に必要な月平均純資産増加。現在純資産が不明なら null。
  final double? requiredMonthlySurplus;

  /// 直近 [months] か月 (当月含む) のうち返済後残りを算出できる月数。
  final int trackedMonths;

  /// 直近 [months] か月の返済後残り累計 (追跡済み月のみ)。
  final double trackedCashflowTotal;

  /// 直近 [months] か月の支払済返済等合計 (追跡済み月のみ)。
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

  /// 余剰残金で引く未払い合計 (給与サイクル分) とその内訳。
  /// 支払予定表の当月未払い合計とは集計範囲が異なるため併記する。
  final double? surplusUnpaidTotal;
  final List<AssetUnpaidPaymentBreakdownEntry> surplusUnpaidBreakdown;

  const AssetMonthlyCashflowReview({
    required this.year,
    required this.netWorthGoal,
    required this.months,
    required this.horizons,
    required this.categoryExpenses,
    this.surplusUnpaidTotal,
    this.surplusUnpaidBreakdown = const [],
  });

  List<AssetMonthlyReviewMonth> get recordedMonths =>
      months.where((m) => m.hasRecord).toList(growable: false);

  /// 月末残高または支払済返済等の実データが不足する月 (未来月除く)。
  ///
  /// 収入だけ給与明細実額がある月も含むが、その月の不足項目は
  /// [AssetMonthlyReviewMonth.missingFields] で確認できる。
  /// スナップショットがあり収入だけ未追跡の月は従来どおり含めない
  /// (月別明細の「収入未登録」表示で示す)。
  List<AssetMonthlyReviewMonth> get missingMonths => months
      .where(
        (m) => !m.isFutureMonth && (m.netWorth == null || m.expense == null),
      )
      .toList(growable: false);

  AssetMonthlyReviewMonth? get latestRecorded {
    final recorded = recordedMonths;
    return recorded.isEmpty ? null : recorded.last;
  }

  /// 純資産実額のある直近の月 (収入だけ実額の月は対象にしない)。
  AssetMonthlyReviewMonth? get latestNetWorthMonth {
    for (final month in months.reversed) {
      if (month.netWorth != null) return month;
    }
    return null;
  }

  double? get latestNetWorth => latestNetWorthMonth?.netWorth;

  double? get remainingToGoal {
    final latest = latestNetWorth;
    return latest == null ? null : netWorthGoal - latest;
  }

  /// 完了月の直近から数えた連続黒字月数。
  ///
  /// 進行中の当月は除く。純資産が減少した月や増減不明の月で途切れる。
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

  /// 年初来の純資産増加合計 (投資原資の目安)。完了月の正の増減のみ。
  double get surplusToInvestmentYearToDate {
    var total = 0.0;
    for (final month in months) {
      final change = month.netWorthChange;
      if (change != null && change > 0) total += change;
    }
    return total;
  }

  /// 純資産が増加した直近の完了月。横ばいは投資原資がないため除く。
  AssetMonthlyReviewMonth? get latestCompletedSurplusMonth {
    for (final month in months.reversed) {
      final change = month.netWorthChange;
      if (change != null && change > 0) return month;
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

  /// 余剰側未払い (給与サイクル分) と支払予定表の当月未払いの差。
  double? get surplusUnpaidDiff {
    final current = currentMonth;
    if (surplusUnpaidTotal == null || current?.unpaidPayment == null) {
      return null;
    }
    return surplusUnpaidTotal! - current!.unpaidPayment!;
  }
}

class AssetMonthlyCashflowReviewService {
  const AssetMonthlyCashflowReviewService();

  static const double defaultNetWorthGoal = 10000000;

  /// マネーフォワード (MF) 連携口座の月末純残高 (monthKey=YYYY-MM)。
  ///
  /// 2026-12-27 にユーザーから取得した値。連携は銀行・大塚CL・横浜など
  /// 一部口座のみで、アコム等の負債の大半は未連携のため、これ単体は
  /// 総純資産ではない (部分カバレッジ)。純資産推定の月次の動きを反映する
  /// 表示用推定にだけ使い、資産データ (スナップショット等) には一切
  /// 書き込まない。
  static const Map<String, double> defaultMoneyForwardNetByMonth = {
    '2026-01': -38416,
    '2026-02': -315373,
    '2026-03': -306522,
    '2026-04': -330335,
    '2026-05': -344126,
    '2026-06': -122721,
    '2026-07': -98989,
    '2026-08': -491269,
    '2026-09': -384816,
    '2026-10': -457515,
  };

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

    /// 現在の純資産。当月は推定や古い月末記録ではなく現在値を使う。
    double? currentNetWorth,

    /// 当給料サイクルの収入・支出実績。当月の収入が未登録 (null/0) の
    /// ときに表示用に連携する。進行中の当月は黒字判定から除く。
    double? salaryCycleIncome,
    double? salaryCycleExpense,

    /// 月別実収入 (monthKey=YYYY-MM → 給与明細手取り合計)。
    ///
    /// スナップショット収入 (monthlyReceivedIncomeTotal) が無い月だけを
    /// この実額で埋める。両方ある月は合算も max もせずスナップショットを
    /// 正とする: スナップショット収入は給与を含む「受取済み収入合計」で、
    /// 給与明細はその内訳のため、足すと二重計上になり、max は給与以外の
    /// 収入がある月・明細登録が遅れた月で根拠のない値を選ぶことになる。
    /// 非有限・0以下・不正な monthKey は無視する。
    Map<String, double> actualIncomeByMonth = const {},
    double? surplusUnpaidTotal,
    List<AssetUnpaidPaymentBreakdownEntry> surplusUnpaidBreakdown = const [],

    /// MF連携口座の月末純残高 (部分カバレッジ、表示用推定専用)。
    /// 既定は [defaultMoneyForwardNetByMonth]。空マップなら実績月の
    /// 線形補間のみで推定する。非有限・不正な monthKey は無視する。
    Map<String, double> moneyForwardNetByMonth = defaultMoneyForwardNetByMonth,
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

    final actualIncome = <String, double>{
      for (final entry in actualIncomeByMonth.entries)
        if (RegExp(r'^\d{4}-\d{2}$').hasMatch(entry.key.trim()) &&
            entry.value.isFinite &&
            entry.value > 0)
          entry.key.trim(): entry.value,
    };

    final currentKey = _monthKey(asOf);
    final rawMonths = <AssetMonthlyReviewMonth>[
      for (var month = 1; month <= 12; month++)
        _month(
          key: '${asOf.year}-${month.toString().padLeft(2, '0')}',
          snapshot: byKey['${asOf.year}-${month.toString().padLeft(2, '0')}'],
          previousNetWorth:
              byKey[_monthKey(DateTime(asOf.year, month - 1))]?.netWorth,
          currentKey: currentKey,
          actualIncome:
              actualIncome['${asOf.year}-${month.toString().padLeft(2, '0')}'],
        ),
    ];
    final linkedMonths = [
      for (final month in rawMonths)
        if (!month.isCurrentMonth)
          month
        else
          _linkCurrentMonth(
            month,
            currentNetWorth: currentNetWorth,
            salaryCycleIncome: salaryCycleIncome,
            salaryCycleExpense: salaryCycleExpense,
            actualIncome: actualIncome[currentKey],
          ),
    ];
    final moneyForwardNet = <String, double>{
      for (final entry in moneyForwardNetByMonth.entries)
        if (RegExp(r'^\d{4}-\d{2}$').hasMatch(entry.key.trim()) &&
            entry.value.isFinite)
          entry.key.trim(): entry.value,
    };
    final months = _withEstimates(linkedMonths, moneyForwardNet);

    final latestNetWorth = months
        .where((m) => m.netWorth != null)
        .map((m) => m.netWorth!)
        .lastOrNull;
    final remaining = latestNetWorth == null
        ? null
        : netWorthGoal - latestNetWorth;

    // 長期スパンは年をまたぐため、全スナップショットから追跡月を拾う。
    // スナップショット収入が無く給与明細実額で埋めた月も、支出実額が
    // ある場合に限り追跡月として数える (収入だけの月は支出不明のため
    // 含めない)。収入の優先順位は月別明細と同じくスナップショット優先。
    final allTracked = <({String key, double income, double expense})>[
      for (final e in byKey.entries)
        if (e.key.compareTo(currentKey) <= 0 &&
            (e.value.monthlyReceivedIncomeTotal ?? actualIncome[e.key]) !=
                null &&
            e.key != currentKey)
          (
            key: e.key,
            income: e.value.monthlyReceivedIncomeTotal ?? actualIncome[e.key]!,
            expense: e.value.monthlyPaidPaymentTotal,
          ),
      // 当月は連携済み実績 (給料サイクル含む) を追跡月として数える。
      if (months.lastWhere((m) => m.isCurrentMonth).cashflow != null)
        (
          key: currentKey,
          income: months.lastWhere((m) => m.isCurrentMonth).income!,
          expense: months.lastWhere((m) => m.isCurrentMonth).expense!,
        ),
    ]..sort((a, b) => a.key.compareTo(b.key));

    final horizons = <AssetMonthlyReviewHorizon>[
      for (final span in horizonSpans)
        _horizon(span, allTracked, currentKey, remaining),
    ];

    final categories =
        categoryExpenses.entries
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
      surplusUnpaidTotal: surplusUnpaidTotal,
      surplusUnpaidBreakdown: surplusUnpaidBreakdown,
    );
  }

  /// 当月行へ現在値と給料サイクル実績を連携する。
  ///
  /// - 純資産: 現在値があれば推定・古い記録より優先する。
  /// - 収入: 未登録 (null/0) で給料サイクル収入があれば連携し、支出も
  ///   同サイクルの実績にそろえる。
  AssetMonthlyReviewMonth _linkCurrentMonth(
    AssetMonthlyReviewMonth month, {
    required double? currentNetWorth,
    required double? salaryCycleIncome,
    required double? salaryCycleExpense,
    required double? actualIncome,
  }) {
    // 当月収入の優先順位: スナップショット受取済み合計 > 給料サイクル
    // 実績 (支出と対で連携) > 給与明細実額。同じ給与を二重に数えない。
    final linkCycleIncome =
        (month.income == null ||
            month.income == 0 ||
            month.incomeFromPayslip) &&
        salaryCycleIncome != null &&
        salaryCycleIncome > 0;
    final linkPayslipIncome =
        !linkCycleIncome &&
        (month.income == null || month.income == 0) &&
        actualIncome != null;
    if (currentNetWorth == null && !linkCycleIncome && !linkPayslipIncome) {
      return month;
    }
    return AssetMonthlyReviewMonth(
      monthKey: month.monthKey,
      netWorth: currentNetWorth ?? month.netWorth,
      previousNetWorth: month.previousNetWorth,
      income: linkCycleIncome
          ? salaryCycleIncome
          : linkPayslipIncome
          ? actualIncome
          : month.income,
      expense: linkCycleIncome
          ? (salaryCycleExpense ?? month.expense)
          : month.expense,
      scheduledPayment: month.scheduledPayment,
      paidPayment: month.paidPayment,
      unpaidPayment: month.unpaidPayment,
      isCurrentMonth: month.isCurrentMonth,
      isFutureMonth: month.isFutureMonth,
      fromSalaryCycle: linkCycleIncome,
      netWorthIsCurrentValue: currentNetWorth != null,
      incomeFromPayslip:
          !linkCycleIncome && (linkPayslipIncome || month.incomeFromPayslip),
    );
  }

  /// 月末残高または支払済返済等が不足する月 (未来月除く) の不足項目だけを
  /// 他月の実績から推定補完する。収入実額がある月は収入を推定で
  /// 上書きしない。スナップショットがあり収入だけ未追跡の月は
  /// 従来どおり推定しない (「収入未登録」と表示する)。
  ///
  /// 推定方法:
  /// - 純資産: その月のMF月末残高 (連携口座のみ) + 補間した差額。
  ///   差額の基準月は純資産実績とMF値の両方がある月で、差額 =
  ///   実績純資産 − MF値 (未連携の負債等)。差額は基準月の間を線形補間し、
  ///   範囲外は最も近い基準月の差額を使う。MF値または基準月がなければ
  ///   実績純資産を線形補間し、範囲外は最も近い実績値を使う。
  ///   純資産実績がなければ推定しない。
  /// - 収入・支払済返済等: 両方に実額がある月の平均。
  /// 推定値は表示専用で、黒字判定・連続黒字・投資原資・実績平均には含めない。
  /// MF値は推定にのみ使い、netWorth (実績) には書き込まない。
  List<AssetMonthlyReviewMonth> _withEstimates(
    List<AssetMonthlyReviewMonth> raw,
    Map<String, double> moneyForwardNet,
  ) {
    final recorded = raw.where((m) => m.netWorth != null).toList();
    final tracked = raw.where((m) => m.cashflow != null).toList();
    if (recorded.isEmpty && tracked.isEmpty) return raw;

    double? average(List<double> values) =>
        values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;
    final estimatedIncome = average([for (final m in tracked) m.income!]);
    final estimatedExpense = average([for (final m in tracked) m.expense!]);

    final recordedPoints = [
      for (final m in recorded) (month: m.month, value: m.netWorth!),
    ];
    final differenceAnchors = [
      for (final m in recorded)
        if (moneyForwardNet[m.monthKey] != null)
          (month: m.month, value: m.netWorth! - moneyForwardNet[m.monthKey]!),
    ];

    return [
      for (final month in raw)
        if (month.isFutureMonth ||
            (month.netWorth != null && month.expense != null))
          month
        else
          _estimatedMonth(
            month,
            estimatedIncome: estimatedIncome,
            estimatedExpense: estimatedExpense,
            recordedPoints: recordedPoints,
            differenceAnchors: differenceAnchors,
            moneyForwardNet: moneyForwardNet[month.monthKey],
          ),
    ];
  }

  AssetMonthlyReviewMonth _estimatedMonth(
    AssetMonthlyReviewMonth month, {
    required double? estimatedIncome,
    required double? estimatedExpense,
    required List<({int month, double value})> recordedPoints,
    required List<({int month, double value})> differenceAnchors,
    required double? moneyForwardNet,
  }) {
    final needsNetWorth = month.netWorth == null && recordedPoints.isNotEmpty;
    final double? estimatedNetWorth;
    final bool useMoneyForward;
    if (!needsNetWorth) {
      estimatedNetWorth = null;
      useMoneyForward = false;
    } else if (moneyForwardNet != null && differenceAnchors.isNotEmpty) {
      estimatedNetWorth =
          moneyForwardNet + _interpolate(month.month, differenceAnchors);
      useMoneyForward = true;
    } else {
      estimatedNetWorth = _interpolate(month.month, recordedPoints);
      useMoneyForward = false;
    }
    return AssetMonthlyReviewMonth(
      monthKey: month.monthKey,
      netWorth: month.netWorth,
      previousNetWorth: month.previousNetWorth,
      income: month.income,
      expense: month.expense,
      scheduledPayment: month.scheduledPayment,
      paidPayment: month.paidPayment,
      unpaidPayment: month.unpaidPayment,
      isCurrentMonth: month.isCurrentMonth,
      isFutureMonth: month.isFutureMonth,
      fromSalaryCycle: month.fromSalaryCycle,
      netWorthIsCurrentValue: month.netWorthIsCurrentValue,
      incomeFromPayslip: month.incomeFromPayslip,
      estimatedNetWorth: estimatedNetWorth,
      estimatedIncome: month.income == null ? estimatedIncome : null,
      estimatedExpense: month.expense == null ? estimatedExpense : null,
      netWorthEstimateFromMoneyForward: useMoneyForward,
    );
  }

  /// 月昇順の [points] の間を線形補間し、範囲外では端の値を維持する。
  double _interpolate(int month, List<({int month, double value})> points) {
    if (month <= points.first.month) return points.first.value;
    if (month >= points.last.month) return points.last.value;

    double along(({int month, double value}) a, ({int month, double value}) b) {
      final slope = (b.value - a.value) / (b.month - a.month);
      return a.value + slope * (month - a.month);
    }

    for (var i = 0; i < points.length - 1; i++) {
      final before = points[i];
      final after = points[i + 1];
      if (before.month < month && month < after.month) {
        return along(before, after);
      }
    }
    // 点の月そのもの (通常は呼ばれない)。
    return points.firstWhere((p) => p.month == month).value;
  }

  AssetMonthlyReviewMonth _month({
    required String key,
    required AssetLiabilityMonthlySnapshot? snapshot,
    required double? previousNetWorth,
    required String currentKey,
    required double? actualIncome,
  }) {
    final snapshotIncome = snapshot?.monthlyReceivedIncomeTotal;
    // 未来月の実収入は受け取っていないため表示しない。
    final payslipIncome = key.compareTo(currentKey) > 0 ? null : actualIncome;
    return AssetMonthlyReviewMonth(
      monthKey: key,
      netWorth: snapshot?.netWorth,
      previousNetWorth: previousNetWorth,
      // スナップショット収入 (受取済み合計) がある月はそれを正とし、
      // 給与明細実額は足さない (二重計上防止)。無い月だけ実額で埋める。
      income: snapshotIncome ?? payslipIncome,
      expense: snapshot?.monthlyPaidPaymentTotal,
      scheduledPayment: snapshot?.monthlyScheduledPaymentTotal,
      paidPayment: snapshot?.monthlyPaidPaymentTotal,
      unpaidPayment: snapshot?.monthlyUnpaidPaymentTotal,
      isCurrentMonth: key == currentKey,
      isFutureMonth: key.compareTo(currentKey) > 0,
      incomeFromPayslip: snapshotIncome == null && payslipIncome != null,
    );
  }

  AssetMonthlyReviewHorizon _horizon(
    ({String label, int months}) span,
    List<({String key, double income, double expense})> allTracked,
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
      cashflowTotal += entry.income - entry.expense;
      expenseTotal += entry.expense;
    }
    return AssetMonthlyReviewHorizon(
      label: span.label,
      months: span.months,
      requiredMonthlySurplus: remaining == null
          ? null
          : remaining / span.months,
      trackedMonths: tracked,
      trackedCashflowTotal: cashflowTotal,
      trackedExpenseTotal: expenseTotal,
    );
  }

  static String _monthKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';
}
