import 'dart:math';

import 'package:my_web_app/models/asset_liability_workbook.dart';

/// カレンダー用の負債入力(重量級の workbook 行から必要項目だけ写す)。
class AssetCalendarDebtInput {
  const AssetCalendarDebtInput({
    required this.name,
    required this.balance,
    required this.paymentDay,
    this.scheduledPaymentAmount = 0,
    this.isDirectCashflowTarget = true,
    this.isFixedCost = false,
    this.id = '',
    this.recurringFixedCostId,
    this.billingAccountId,
    this.includedInBillingAccount = false,
    this.paymentMethod,
    this.paid = false,
    this.paidPeriodStart,
    this.paidPeriodEndExclusive,
    this.paymentSourceAccountName,
    this.paymentSourceAccountKind,
    this.paymentAmountEstimated = true,
    this.billingConfirmed = false,
  });

  factory AssetCalendarDebtInput.fromDebtRow(
    AssetLiabilityDebtRow row, {
    Map<String, int>? paymentDayOverrides,
    Map<String, AssetLiabilityAccountKind> sourceAccountKindsById = const {},
    DateTime? paidPeriodStart,
    DateTime? paidPeriodEndExclusive,
  }) {
    final overrideDay =
        paymentDayOverrides?[row.id] ?? paymentDayOverrides?[row.name];
    return AssetCalendarDebtInput(
      id: row.id,
      recurringFixedCostId: row.recurringFixedCostId,
      billingAccountId: row.billingAccountId,
      includedInBillingAccount: row.includedInBillingAccount,
      paymentMethod: row.paymentMethod,
      name: row.name,
      balance: row.balance,
      paymentDay: overrideDay ?? row.paymentDay,
      scheduledPaymentAmount: row.scheduledPaymentAmount,
      isDirectCashflowTarget: row.isDirectCashflowTarget,
      isFixedCost: row.kind == AssetLiabilityAccountKind.utility ||
          row.fullPaymentEstimate,
      paid: row.paid,
      paidPeriodStart: paidPeriodStart,
      paidPeriodEndExclusive: paidPeriodEndExclusive,
      paymentSourceAccountKind:
          sourceAccountKindsById[row.paymentSourceAccountId],
      paymentSourceAccountName: row.paymentSourceAccountName,
      paymentAmountEstimated: row.paymentAmountEstimated,
      billingConfirmed: row.billingConfirmed,
    );
  }

  /// workbook 行ID(支払日移動などのアクション連携用)。
  final String id;
  final String? recurringFixedCostId;
  final String? billingAccountId;
  final bool includedInBillingAccount;
  final AssetLiabilityPaymentMethod? paymentMethod;
  final String name;
  final double balance;
  final int? paymentDay;
  final double scheduledPaymentAmount;
  final bool isDirectCashflowTarget;

  /// 家賃・通信費・サブスク等の全額支払い固定費か。
  /// true の行は返済額ではなく固定費額へ集計する。
  final bool isFixedCost;

  /// 支払完了済みフラグ。
  final bool paid;

  /// Period whose saved paid state this row represents. Null retains the legacy
  /// conservative rule for future dates; callers must not invent a period.
  final DateTime? paidPeriodStart;
  final DateTime? paidPeriodEndExclusive;
  final AssetLiabilityAccountKind? paymentSourceAccountKind;

  /// カード原資の固定費は利用日には現金を減らさない。
  /// 請求先・引落日は推測せず、カード請求側の照合へ残す。
  bool get isCardFundedFixedCost =>
      isFixedCost &&
      (paymentSourceAccountKind == AssetLiabilityAccountKind.creditCard ||
          paymentSourceAccountKind == AssetLiabilityAccountKind.shoppingDebt);

  bool get hasPaymentRoutingConflict =>
      paymentMethod == AssetLiabilityPaymentMethod.direct &&
      paymentSourceAccountKind == AssetLiabilityAccountKind.creditCard;

  final String? paymentSourceAccountName;
  final bool paymentAmountEstimated;
  final bool billingConfirmed;
}

/// カレンダーに載せる日次イベントの種別。
enum AssetCalendarEventKind {
  salary,
  expectedInflow,
  debtPayment,
  subscription,
  expense,
  income,
  borrowing,
  transfer,
  revolvingUsage,
  debtGuardBorrowingViolation,
}

/// 入金予定の入力(ストアのモデルから必要項目だけ写す)。
class AssetCalendarInflowInput {
  const AssetCalendarInflowInput({
    required this.date,
    required this.amount,
    required this.label,
  });

  final DateTime date;
  final double amount;
  final String label;
}

/// リボ払いカードの利用明細入力(利用日は現金見込みを減算しない)。
class AssetCalendarRevolvingUsageInput {
  const AssetCalendarRevolvingUsageInput({
    required this.date,
    required this.accountName,
    required this.description,
    required this.amount,
    this.sourceId,
    this.isUncoveredShortfall = false,
  });

  final DateTime date;
  final String accountName;
  final String description;
  final double amount;
  final String? sourceId;
  final bool isUncoveredShortfall;
}

/// Debt Guard (`additional_borrowing`) 違反日次イベント入力。
class AssetCalendarDebtGuardViolationInput {
  const AssetCalendarDebtGuardViolationInput({
    required this.date,
    required this.note,
    this.sourceId,
  });

  final DateTime date;
  final String note;
  final String? sourceId;
}

/// カレンダー1イベント。amount は不明な場合 null。
class AssetCalendarEvent {
  const AssetCalendarEvent({
    required this.kind,
    required this.label,
    this.amount,
    this.sourceId,
    this.isPaid = false,
    this.affectsCashProjection = true,
    this.paymentMethodUnverified = false,
    this.paymentSourceAccountName,
    this.paymentAmountEstimated = true,
    this.billingConfirmed = false,
    this.unreconciledExpense = false,
    this.balanceDifferenceAutoRecorded = false,
  });

  final AssetCalendarEventKind kind;
  final String label;
  final double? amount;

  /// 元データのID(debtPayment は workbook 行ID)。アクション連携用。
  final String? sourceId;

  /// 支払完了済みフラグ。
  final bool isPaid;
  final bool affectsCashProjection;
  final bool paymentMethodUnverified;
  final String? paymentSourceAccountName;
  final bool paymentAmountEstimated;
  final bool billingConfirmed;

  /// 既存expense内の参照フラグ。収支へ追加加算しない。
  final bool unreconciledExpense;
  final bool balanceDifferenceAutoRecorded;
}

/// 1日分のサマリ。支出/収入はフロー記録の合算。
class AssetCalendarDaySummary {
  const AssetCalendarDaySummary({
    required this.date,
    required this.expenseTotal,
    required this.incomeTotal,
    required this.events,
    this.scheduledOutflow = 0,
    this.projectedBalance,
  });

  final DateTime date;
  final double expenseTotal;
  final double incomeTotal;
  final List<AssetCalendarEvent> events;

  /// この日に予定されている支払(返済+固定費)の合計。
  final double scheduledOutflow;

  /// 月初の現金・預金から支払予定だけを引いた保守的な見込み残高。
  /// 入金(給料等)は加算しない。起点残高が未指定なら null。
  final double? projectedBalance;

  bool get isShortfall => projectedBalance != null && projectedBalance! < 0;

  bool _has(AssetCalendarEventKind kind) =>
      events.any((event) => event.kind == kind);

  bool get hasSalary => _has(AssetCalendarEventKind.salary);

  bool get hasDebtPayment => _has(AssetCalendarEventKind.debtPayment);

  bool get hasSubscription => _has(AssetCalendarEventKind.subscription);

  bool get hasExpectedInflow => _has(AssetCalendarEventKind.expectedInflow);

  bool get hasIncome => incomeTotal > 0;

  bool get hasBorrowing => _has(AssetCalendarEventKind.borrowing);

  bool get hasTransfer => _has(AssetCalendarEventKind.transfer);

  bool get hasRevolvingUsage => _has(AssetCalendarEventKind.revolvingUsage);

  bool get hasDebtGuardBorrowingViolation =>
      _has(AssetCalendarEventKind.debtGuardBorrowingViolation);

  bool get hasAdditionalDebtActivity =>
      hasBorrowing || hasRevolvingUsage || hasDebtGuardBorrowingViolation;

  double get borrowingTotal => events
      .where((event) => event.kind == AssetCalendarEventKind.borrowing)
      .fold<double>(0, (sum, event) => sum + (event.amount ?? 0));

  double get revolvingUsageTotal => events
      .where((event) => event.kind == AssetCalendarEventKind.revolvingUsage)
      .fold<double>(0, (sum, event) => sum + (event.amount ?? 0));

  bool get hasUnreconciledExpense => events.any(
        (event) =>
            event.kind == AssetCalendarEventKind.expense &&
            event.unreconciledExpense,
      );

  double get unreconciledExpenseTotal => events
      .where(
        (event) =>
            event.kind == AssetCalendarEventKind.expense &&
            event.unreconciledExpense,
      )
      .fold<double>(
        0,
        (sum, event) => sum + (event.amount ?? 0),
      );

  bool get hasAnyEvent => events.isNotEmpty;
}

/// 表示期間(暦月 or 給料日サイクル)のカレンダー。weeks は日曜始まり・null は空セル。
class AssetPaymentCalendarMonth {
  const AssetPaymentCalendarMonth({
    required this.month,
    required this.rangeStart,
    required this.rangeEndExclusive,
    required this.days,
    required this.weeks,
    this.scheduledDebtPaymentTotal = 0,
    this.subscriptionTotal = 0,
    this.firstShortfallDate,
    this.worstProjectedBalance,
  });

  final DateTime month;

  /// 表示期間の開始日(暦月なら1日 / 給料日サイクルなら給料日)。
  final DateTime rangeStart;

  /// 表示期間の終了(排他)。
  final DateTime rangeEndExclusive;

  final List<AssetCalendarDaySummary> days;
  final List<List<AssetCalendarDaySummary?>> weeks;

  /// 期間内の返済予定額合計(金額が分かるもののみ)。
  final double scheduledDebtPaymentTotal;

  /// 期間内の固定費(utility・サブスク)請求額合計。
  final double subscriptionTotal;

  /// 見込み残高が最初にマイナスへ落ちる日。資金リスクの早期警告。
  final DateTime? firstShortfallDate;

  /// 月内の見込み残高の最小値(起点未指定なら null)。
  final double? worstProjectedBalance;

  /// ショート回避に必要な追加入金額(=最大不足幅)。ショートなしなら 0。
  double get shortfallRecoveryAmount =>
      worstProjectedBalance != null && worstProjectedBalance! < 0
          ? -worstProjectedBalance!
          : 0;

  double get scheduledOutflowTotal =>
      scheduledDebtPaymentTotal + subscriptionTotal;

  AssetCalendarDaySummary? dayFor(DateTime date) {
    for (final day in days) {
      if (day.date.year == date.year &&
          day.date.month == date.month &&
          day.date.day == date.day) {
        return day;
      }
    }
    return null;
  }
}

/// フロー記録・サブスク請求日・負債返済日・給料日を月カレンダーへ集約する。
/// 入力はページが保持する生データ(Supabase row の Map)をそのまま受ける。
class AssetPaymentCalendarService {
  const AssetPaymentCalendarService();

  /// wealth_struggles の action_type 分類(ページ実装と同一)。
  static const Set<String> expenseActionTypes = <String>{'expense'};
  static const Set<String> incomeActionTypes = <String>{'conquer'};

  static const double _epsilon = 0.01;

  /// 31日などが短い月に食い込む場合は月末日に丸める(2月の26日締め等)。
  /// Only caller-supplied, evidenced legacy-to-recurring identities resolve a
  /// contract. The two IDs are different namespaces; names and prices do not.
  static AssetCalendarDebtInput? resolvedSubscriptionDebt(
    Map<String, dynamic> subscription,
    List<AssetCalendarDebtInput> debts, {
    Map<String, String> subscriptionFixedCostIds = const <String, String>{},
  }) {
    final legacyId = subscription['id']?.toString();
    final costId = subscriptionFixedCostIds[legacyId];
    if (costId == null || costId.isEmpty) return null;
    final matches = debts.where((row) => row.recurringFixedCostId == costId);
    return matches.length == 1 ? matches.single : null;
  }

  static bool subscriptionIsIncludedInCard(
    Map<String, dynamic> subscription,
    List<AssetCalendarDebtInput> debts, {
    Map<String, String> subscriptionFixedCostIds = const <String, String>{},
  }) {
    final row = resolvedSubscriptionDebt(
      subscription,
      debts,
      subscriptionFixedCostIds: subscriptionFixedCostIds,
    );
    return row != null &&
        row.includedInBillingAccount &&
        row.paymentMethod == AssetLiabilityPaymentMethod.includedInCard &&
        (row.billingAccountId?.isNotEmpty ?? false);
  }

  static bool _paidAppliesOn(
    AssetCalendarDebtInput row,
    DateTime date,
    DateTime? asOf,
  ) {
    if (!row.paid) return false;
    final start = row.paidPeriodStart;
    final end = row.paidPeriodEndExclusive;
    if (start != null && end != null && start.isBefore(end)) {
      return !date.isBefore(start) && date.isBefore(end);
    }
    return asOf == null ||
        !date.isAfter(DateTime(asOf.year, asOf.month, asOf.day));
  }

  static int clampDayToMonth(int day, DateTime month) {
    final lastDay = DateTime(month.year, month.month + 1, 0).day;
    return max(1, min(day, lastDay));
  }

  static List<AssetCalendarRevolvingUsageInput> extractRevolvingUsages({
    required AssetLiabilityWorkbook? workbook,
    required List<AssetLiabilityCardStatementLine> statementLines,
  }) {
    final revolvingAccountIds = <String>{};
    final accountNamesById = <String, String>{};
    final uncoveredIds = <String>{};
    if (workbook != null) {
      for (final row in workbook.debtMasterRows) {
        accountNamesById[row.id] = row.name;
        if (row.isRevolving) {
          revolvingAccountIds.add(row.id);
          for (final item in row.revolvingBilling?.usageItems ??
              const <AssetLiabilityRevolvingUsageItem>[]) {
            if (item.status ==
                AssetLiabilityRevolvingUsageStatus.uncoveredShortfall) {
              uncoveredIds.add(item.id);
            }
          }
        }
      }
    }

    final results = <AssetCalendarRevolvingUsageInput>[];
    for (final line in statementLines) {
      final postedAt = line.postedAt;
      if (postedAt == null ||
          line.isProvisional ||
          line.isConfiguredAdjustment ||
          line.amount <= _epsilon) {
        continue;
      }
      final isRevolvingLine =
          revolvingAccountIds.contains(line.billingAccountId) ||
              line.id.startsWith('revolving_cal_');
      if (!isRevolvingLine) {
        continue;
      }
      final rawAccountName = line.billingAccountName?.trim() ?? '';
      final resolvedName = rawAccountName.isNotEmpty
          ? rawAccountName
          : (accountNamesById[line.billingAccountId] ?? 'リボカード');
      results.add(
        AssetCalendarRevolvingUsageInput(
          date: DateTime(postedAt.year, postedAt.month, postedAt.day),
          accountName: resolvedName,
          description: line.description.trim(),
          amount: line.amount,
          sourceId: line.id,
          isUncoveredShortfall: uncoveredIds.contains(line.id),
        ),
      );
    }
    return results;
  }

  static AssetPaymentCalendarMonth buildMonth({
    required DateTime month,
    required List<Map<String, dynamic>> flows,
    required List<Map<String, dynamic>> subscriptions,
    required List<AssetCalendarDebtInput> debts,
    Map<String, String> subscriptionFixedCostIds = const <String, String>{},
    int? salaryDay,
    double? startingCashBalance,
    List<AssetCalendarInflowInput> expectedInflows =
        const <AssetCalendarInflowInput>[],
    List<AssetCalendarRevolvingUsageInput> revolvingUsages =
        const <AssetCalendarRevolvingUsageInput>[],
    List<AssetCalendarDebtGuardViolationInput> debtGuardViolations =
        const <AssetCalendarDebtGuardViolationInput>[],
  }) {
    return buildRange(
      start: DateTime(month.year, month.month),
      endExclusive: DateTime(month.year, month.month + 1),
      flows: flows,
      subscriptions: subscriptions,
      debts: debts,
      subscriptionFixedCostIds: subscriptionFixedCostIds,
      salaryDay: salaryDay,
      startingCashBalance: startingCashBalance,
      expectedInflows: expectedInflows,
      revolvingUsages: revolvingUsages,
      debtGuardViolations: debtGuardViolations,
    );
  }

  /// [start]〜[endExclusive)(給料日サイクル等の複数暦月に跨りうる窓)の
  /// カレンダーを組み立てる。支払日・給料日(日指定)は窓内に落ちる暦月へ解決する。
  ///
  /// [asOf] を渡すと予定系(返済・固定費・入金予定)は `asOf` 以降の日付のみ
  /// 予定として計上する(過去分は現在残高に織り込み済みとみなし、実績は
  /// フロー記録が担う)。null なら窓内全日を予定として扱う(暦月互換)。
  static AssetPaymentCalendarMonth buildRange({
    required DateTime start,
    required DateTime endExclusive,
    required List<Map<String, dynamic>> flows,
    required List<Map<String, dynamic>> subscriptions,
    required List<AssetCalendarDebtInput> debts,
    Map<String, String> subscriptionFixedCostIds = const <String, String>{},
    int? salaryDay,
    DateTime? asOf,
    double? startingCashBalance,
    List<AssetCalendarInflowInput> expectedInflows =
        const <AssetCalendarInflowInput>[],
    List<AssetCalendarRevolvingUsageInput> revolvingUsages =
        const <AssetCalendarRevolvingUsageInput>[],
    List<AssetCalendarDebtGuardViolationInput> debtGuardViolations =
        const <AssetCalendarDebtGuardViolationInput>[],
  }) {
    final rangeStart = DateTime(start.year, start.month, start.day);
    final rangeEnd = DateTime(
      endExclusive.year,
      endExclusive.month,
      endExclusive.day,
    );
    // 予定系イベントを計上する下限(この日を含む)。
    final scheduleStart = asOf == null
        ? rangeStart
        : _laterDate(rangeStart, DateTime(asOf.year, asOf.month, asOf.day));
    final expenseByDate = <int, double>{};
    final incomeByDate = <int, double>{};
    final outflowByDate = <int, double>{};
    final inflowByDate = <int, double>{};
    final eventsByDate = <int, List<AssetCalendarEvent>>{};
    var scheduledDebtPaymentTotal = 0.0;
    var subscriptionTotal = 0.0;

    bool inRange(DateTime date) =>
        !date.isBefore(rangeStart) && date.isBefore(rangeEnd);

    bool inSchedule(DateTime date) =>
        !date.isBefore(scheduleStart) && date.isBefore(rangeEnd);

    void addEvent(DateTime date, AssetCalendarEvent event) {
      eventsByDate
          .putIfAbsent(_dateKey(date), () => <AssetCalendarEvent>[])
          .add(event);
    }

    // 当日(前後3日以内)に実績支出フローが記録済みの固定費は、予定側を
    // 表示・計上しない。予定日当日は asOf 以降のため予定が残り、実績と
    // 二重表示・資金繰り見込みの二重控除になっていた
    // (例: 固定費 KDDI ¥5,764 と現金支出 [現金] KDDI ¥5,990)。
    // 照合は名称一致+金額近似(±20%または¥1,000の大きい方)に限定し、
    // 1つの実績フローは1件の予定にだけ充当する。
    String normalizeLabel(String value) =>
        value.toLowerCase().replaceAll(RegExp(r'[\s　\[\]【】()（）・\-_/／:：]'), '');
    final expenseFlowCandidates =
        <({DateTime date, String label, double amount})>[];
    for (final flow in flows) {
      if (!expenseActionTypes.contains(flow['action_type']?.toString())) {
        continue;
      }
      final occurredAt = DateTime.tryParse(
        flow['occurred_at']?.toString() ?? '',
      )?.toLocal();
      final amount = (flow['amount'] as num?)?.toDouble().abs() ?? 0;
      if (occurredAt == null || amount <= _epsilon) {
        continue;
      }
      expenseFlowCandidates.add((
        date: DateTime(occurredAt.year, occurredAt.month, occurredAt.day),
        label: normalizeLabel(flow['description']?.toString() ?? ''),
        amount: amount,
        // ignore: require_trailing_commas
      ));
    }
    final consumedExpenseFlows = <int>{};
    bool consumeMatchingExpenseFlow({
      required String name,
      required double? scheduledAmount,
      required DateTime date,
    }) {
      final normalizedName = normalizeLabel(name);
      if (normalizedName.length < 2 ||
          scheduledAmount == null ||
          scheduledAmount <= _epsilon) {
        return false;
      }
      final tolerance = max(1000.0, scheduledAmount * 0.2);
      for (var i = 0; i < expenseFlowCandidates.length; i++) {
        if (consumedExpenseFlows.contains(i)) {
          continue;
        }
        final candidate = expenseFlowCandidates[i];
        if (candidate.date.difference(date).inDays.abs() > 3) {
          continue;
        }
        if (!candidate.label.contains(normalizedName)) {
          continue;
        }
        if ((candidate.amount - scheduledAmount).abs() > tolerance) {
          continue;
        }
        consumedExpenseFlows.add(i);
        return true;
      }
      return false;
    }

    // 窓に重なる暦月ごとに「毎月N日」を実日付へ解決する(月末クランプ)。
    // 窓は高々2暦月に跨るが、任意長でも正しく動く。
    final overlappingMonths = <DateTime>[];
    if (rangeStart.isBefore(rangeEnd)) {
      final lastMonth = DateTime(
        rangeEnd.year,
        rangeEnd.month,
        rangeEnd.day,
      ).subtract(const Duration(days: 1));
      var cursor = DateTime(rangeStart.year, rangeStart.month);
      final endMonth = DateTime(lastMonth.year, lastMonth.month);
      while (!cursor.isAfter(endMonth)) {
        overlappingMonths.add(cursor);
        cursor = DateTime(cursor.year, cursor.month + 1);
      }
    }

    if (salaryDay != null && salaryDay > 0) {
      for (final month in overlappingMonths) {
        final date = DateTime(
          month.year,
          month.month,
          clampDayToMonth(salaryDay, month),
        );
        if (inRange(date)) {
          addEvent(
            date,
            const AssetCalendarEvent(
              kind: AssetCalendarEventKind.salary,
              label: '給料日',
            ),
          );
        }
      }
    }

    for (final inflow in expectedInflows) {
      final date = DateTime(
        inflow.date.year,
        inflow.date.month,
        inflow.date.day,
      );
      if (!inSchedule(date) || inflow.amount <= 0) {
        continue;
      }
      inflowByDate[_dateKey(date)] =
          (inflowByDate[_dateKey(date)] ?? 0) + inflow.amount;
      addEvent(
        date,
        AssetCalendarEvent(
          kind: AssetCalendarEventKind.expectedInflow,
          label: inflow.label,
          amount: inflow.amount,
        ),
      );
    }

    for (final row in debts) {
      final paymentDay = row.paymentDay;
      if (paymentDay == null || paymentDay <= 0) {
        continue;
      }
      if (row.balance >= -_epsilon || !row.isDirectCashflowTarget) {
        continue;
      }
      for (final month in overlappingMonths) {
        final date = DateTime(
          month.year,
          month.month,
          clampDayToMonth(paymentDay, month),
        );
        if (!inSchedule(date)) {
          continue;
        }
        final effectivePaid = _paidAppliesOn(row, date, asOf);
        // 実績支出が記録済みの固定費は予定を出さない(実績側が正)。
        if (row.isFixedCost &&
            !row.isCardFundedFixedCost &&
            !effectivePaid &&
            consumeMatchingExpenseFlow(
              name: row.name,
              scheduledAmount: row.scheduledPaymentAmount,
              date: date,
            )) {
          continue;
        }
        final amount = (!effectivePaid && row.scheduledPaymentAmount > _epsilon)
            ? row.scheduledPaymentAmount
            : null;
        if (amount != null && !row.isCardFundedFixedCost) {
          if (row.isFixedCost) {
            subscriptionTotal += amount;
          } else {
            scheduledDebtPaymentTotal += amount;
          }
          outflowByDate[_dateKey(date)] =
              (outflowByDate[_dateKey(date)] ?? 0) + amount;
        }
        addEvent(
          date,
          AssetCalendarEvent(
            kind: row.isFixedCost
                ? AssetCalendarEventKind.subscription
                : AssetCalendarEventKind.debtPayment,
            paymentMethodUnverified: row.hasPaymentRoutingConflict,
            label: row.isCardFundedFixedCost
                ? '${row.name}（カード利用・現金引落なし・請求先要照合）'
                : row.hasPaymentRoutingConflict
                    ? '${row.name}（支払方式とカード原資が不一致・要照合）'
                    : row.isFixedCost
                        ? (effectivePaid ? '${row.name} (支払済)' : row.name)
                        : (effectivePaid
                            ? '${row.name} (支払済)'
                            : '${row.name} 返済'),
            amount: amount,
            sourceId: row.id.isEmpty ? null : row.id,
            isPaid: effectivePaid,
            affectsCashProjection: amount != null && !row.isCardFundedFixedCost,
            paymentSourceAccountName: row.paymentSourceAccountName,
            paymentAmountEstimated: row.paymentAmountEstimated,
            billingConfirmed: row.billingConfirmed,
          ),
        );
      }
    }

    for (final subscription in subscriptions) {
      final dueDate = DateTime.tryParse(
        subscription['due_date']?.toString() ?? '',
      )?.toLocal();
      if (dueDate == null) {
        continue;
      }
      final date = DateTime(dueDate.year, dueDate.month, dueDate.day);
      if (!inSchedule(date)) {
        continue;
      }
      final name = subscription['service_name']?.toString().trim() ?? '';
      final price = (subscription['price'] as num?)?.toDouble();
      final resolved = resolvedSubscriptionDebt(
        subscription,
        debts,
        subscriptionFixedCostIds: subscriptionFixedCostIds,
      );
      // 実績支出が記録済みの旧固定費も予定を出さない(実績側が正)。
      if (consumeMatchingExpenseFlow(
        name: name,
        scheduledAmount: price,
        date: date,
      )) {
        continue;
      }
      if (subscriptionIsIncludedInCard(
        subscription,
        debts,
        subscriptionFixedCostIds: subscriptionFixedCostIds,
      )) {
        addEvent(
          date,
          AssetCalendarEvent(
            kind: AssetCalendarEventKind.subscription,
            label: '${name.isEmpty ? '固定費' : name}（カード利用・現金引落なし）',
            amount: price,
            affectsCashProjection: false,
          ),
        );
        continue;
      }
      // An explicitly linked direct payment is already represented by its
      // canonical row's due date/amount/paid period. Unlinked legacy rows stay
      // visible as uncertain cash assumptions instead of guessed exclusions.
      if (resolved != null && resolved.isDirectCashflowTarget) continue;
      if (price != null && price > 0) {
        subscriptionTotal += price;
        outflowByDate[_dateKey(date)] =
            (outflowByDate[_dateKey(date)] ?? 0) + price;
      }
      addEvent(
        date,
        AssetCalendarEvent(
          kind: AssetCalendarEventKind.subscription,
          label: '${name.isEmpty ? '固定費' : name}（支払方法未照合・現金支出を仮置き）',
          paymentMethodUnverified: true,
          amount: price,
        ),
      );
    }

    for (final flow in flows) {
      final occurredAt = DateTime.tryParse(
        flow['occurred_at']?.toString() ?? '',
      )?.toLocal();
      if (occurredAt == null) {
        continue;
      }
      final date = DateTime(occurredAt.year, occurredAt.month, occurredAt.day);
      if (!inRange(date)) {
        continue;
      }
      final amount = (flow['amount'] as num?)?.toDouble() ?? 0;
      final actionType = flow['action_type']?.toString() ?? '';
      final description = flow['description']?.toString().trim() ?? '';
      final expenseLabel = description
          .replaceAll(RegExp(r'\s*\[auto_asset_delta:[^\]\r\n]+\]'), '')
          .trim();
      if (expenseActionTypes.contains(actionType)) {
        // 元の記録の見出しに明記されたものだけ。一般購入の説明中の言及は含めない。
        final unreconciled = RegExp(
          r'^(?:\[[^\]]+\]\s*)?(?:使途不明金|使途不明|用途不明金|用途不明)(?:[（(:：\s]|$)',
        ).hasMatch(description);

        expenseByDate[_dateKey(date)] =
            (expenseByDate[_dateKey(date)] ?? 0) + amount.abs();
        addEvent(
          date,
          AssetCalendarEvent(
            kind: AssetCalendarEventKind.expense,
            label: expenseLabel.isEmpty ? '支出' : expenseLabel,
            unreconciledExpense: unreconciled,
            balanceDifferenceAutoRecorded:
                unreconciled && description.contains('残高差分から自動記録'),
            amount: amount.abs(),
          ),
        );
      } else if (actionType == 'borrowing') {
        // Financing is neither earned income nor spending.
        addEvent(
          date,
          AssetCalendarEvent(
            kind: AssetCalendarEventKind.borrowing,
            label: description.isEmpty
                ? '借入受取（収入集計外）'
                : '借入受取（収入集計外）: $description',
            amount: amount.abs(),
            sourceId: flow['id']?.toString(),
          ),
        );
      } else if (actionType == 'transfer') {
        // 口座間・口座から現金への移動は支出/収入へ加算しない。
        addEvent(
          date,
          AssetCalendarEvent(
            kind: AssetCalendarEventKind.transfer,
            label:
                description.isEmpty ? '振替（支出集計外）' : '振替（支出集計外）: $description',
            amount: amount.abs(),
            sourceId: flow['id']?.toString(),
          ),
        );
      } else if (incomeActionTypes.contains(actionType)) {
        incomeByDate[_dateKey(date)] =
            (incomeByDate[_dateKey(date)] ?? 0) + amount.abs();
        addEvent(
          date,
          AssetCalendarEvent(
            kind: AssetCalendarEventKind.income,
            label: description.isEmpty ? '収入' : description,
            amount: amount.abs(),
          ),
        );
      }
    }

    for (final usage in revolvingUsages) {
      final date = DateTime(usage.date.year, usage.date.month, usage.date.day);
      if (!inRange(date) || usage.amount <= _epsilon) {
        continue;
      }
      final account = usage.accountName.trim();
      final desc = usage.description.trim();
      final baseLabel =
          account.isEmpty ? 'リボ利用（現金引落なし）' : 'リボ利用（現金引落なし）: $account';
      final label = desc.isEmpty ? baseLabel : '$baseLabel / $desc';
      addEvent(
        date,
        AssetCalendarEvent(
          kind: AssetCalendarEventKind.revolvingUsage,
          label: label,
          amount: usage.amount.abs(),
          sourceId: usage.sourceId,
          affectsCashProjection: false,
        ),
      );
    }

    for (final violation in debtGuardViolations) {
      final date = DateTime(
        violation.date.year,
        violation.date.month,
        violation.date.day,
      );
      if (!inRange(date)) {
        continue;
      }
      final note = violation.note.trim();
      addEvent(
        date,
        AssetCalendarEvent(
          kind: AssetCalendarEventKind.debtGuardBorrowingViolation,
          label: note.isEmpty
              ? '追加借金ルール違反（Debt Guard）'
              : '追加借金ルール違反（Debt Guard）: $note',
          amount: null,
          sourceId: violation.sourceId,
          affectsCashProjection: false,
        ),
      );
    }

    var runningBalance = startingCashBalance;
    DateTime? firstShortfallDate;
    double? worstProjectedBalance;
    final days = <AssetCalendarDaySummary>[];
    var date = rangeStart;
    while (date.isBefore(rangeEnd)) {
      final key = _dateKey(date);
      final outflow = outflowByDate[key] ?? 0;
      final inflow = inflowByDate[key] ?? 0;
      if (runningBalance != null) {
        runningBalance = runningBalance + inflow - outflow;
      }
      if (firstShortfallDate == null &&
          runningBalance != null &&
          runningBalance < 0) {
        firstShortfallDate = date;
      }
      if (runningBalance != null &&
          (worstProjectedBalance == null ||
              runningBalance < worstProjectedBalance)) {
        worstProjectedBalance = runningBalance;
      }
      days.add(
        AssetCalendarDaySummary(
          date: date,
          expenseTotal: expenseByDate[key] ?? 0,
          incomeTotal: incomeByDate[key] ?? 0,
          events: _sortEvents(
            eventsByDate[key] ?? const <AssetCalendarEvent>[],
          ),
          scheduledOutflow: outflow,
          projectedBalance: runningBalance,
        ),
      );
      date = DateTime(date.year, date.month, date.day + 1);
    }

    return AssetPaymentCalendarMonth(
      month: DateTime(rangeStart.year, rangeStart.month),
      rangeStart: rangeStart,
      rangeEndExclusive: rangeEnd,
      days: days,
      weeks: _buildWeeks(rangeStart, days),
      scheduledDebtPaymentTotal: scheduledDebtPaymentTotal,
      subscriptionTotal: subscriptionTotal,
      firstShortfallDate: firstShortfallDate,
      worstProjectedBalance: worstProjectedBalance,
    );
  }

  static int _dateKey(DateTime date) =>
      date.year * 10000 + date.month * 100 + date.day;

  static DateTime _laterDate(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

  /// [candidateIds] のうち、支払日を [shiftToDay] へ移すことでショートが
  /// 解消する最小の部分集合を返す。同サイズ候補が複数ある場合は
  /// **移動する予定支払額の合計が最小**の組合せを優先する。
  /// 候補7件以上は組合せ爆発を避け全件移動のみ判定する。
  static List<String>? findMinimalShiftSet({
    required DateTime month,
    required List<Map<String, dynamic>> flows,
    required List<Map<String, dynamic>> subscriptions,
    required List<AssetCalendarDebtInput> debts,
    Map<String, String> subscriptionFixedCostIds = const <String, String>{},
    required List<String> candidateIds,
    required int shiftToDay,
    int? salaryDay,
    DateTime? rangeStart,
    DateTime? rangeEndExclusive,
    DateTime? asOf,
    double? startingCashBalance,
    List<AssetCalendarInflowInput> expectedInflows =
        const <AssetCalendarInflowInput>[],
  }) {
    final start = rangeStart ?? DateTime(month.year, month.month);
    final endExclusive =
        rangeEndExclusive ?? DateTime(month.year, month.month + 1);
    bool clears(List<String> subset) {
      final shifted = buildRange(
        start: start,
        endExclusive: endExclusive,
        flows: flows,
        subscriptions: subscriptions,
        subscriptionFixedCostIds: subscriptionFixedCostIds,
        debts: [
          for (final debt in debts)
            if (subset.contains(debt.id))
              AssetCalendarDebtInput(
                id: debt.id,
                recurringFixedCostId: debt.recurringFixedCostId,
                billingAccountId: debt.billingAccountId,
                includedInBillingAccount: debt.includedInBillingAccount,
                paymentMethod: debt.paymentMethod,
                paid: debt.paid,
                paidPeriodStart: debt.paidPeriodStart,
                paidPeriodEndExclusive: debt.paidPeriodEndExclusive,
                paymentSourceAccountKind: debt.paymentSourceAccountKind,
                paymentSourceAccountName: debt.paymentSourceAccountName,
                paymentAmountEstimated: debt.paymentAmountEstimated,
                billingConfirmed: debt.billingConfirmed,
                name: debt.name,
                balance: debt.balance,
                paymentDay: shiftToDay,
                scheduledPaymentAmount: debt.scheduledPaymentAmount,
                isDirectCashflowTarget: debt.isDirectCashflowTarget,
                isFixedCost: debt.isFixedCost,
              )
            else
              debt,
        ],
        salaryDay: salaryDay,
        asOf: asOf,
        startingCashBalance: startingCashBalance,
        expectedInflows: expectedInflows,
      );
      return shifted.firstShortfallDate == null;
    }

    double subsetAmount(List<String> subset) {
      var total = 0.0;
      for (final debt in debts) {
        if (subset.contains(debt.id)) {
          total += debt.scheduledPaymentAmount;
        }
      }
      return total;
    }

    if (candidateIds.length > 6) {
      return clears(candidateIds) ? List<String>.from(candidateIds) : null;
    }
    final maskLimit = 1 << candidateIds.length;
    for (var size = 2; size <= candidateIds.length; size++) {
      List<String>? best;
      var bestAmount = double.infinity;
      for (var mask = 1; mask < maskLimit; mask++) {
        var bits = 0;
        for (var i = 0; i < candidateIds.length; i++) {
          final bit = 1 << i;
          if (mask & bit != 0) {
            bits += 1;
          }
        }
        if (bits != size) {
          continue;
        }
        final subset = <String>[
          for (var i = 0; i < candidateIds.length; i++)
            if (mask & 1 << i != 0) candidateIds[i],
        ];
        if (!clears(subset)) {
          continue;
        }
        final amount = subsetAmount(subset);
        if (amount < bestAmount) {
          best = subset;
          bestAmount = amount;
        }
      }
      if (best != null) {
        return best;
      }
    }
    return null;
  }

  static List<AssetCalendarEvent> _sortEvents(List<AssetCalendarEvent> events) {
    final sorted = List<AssetCalendarEvent>.from(events);
    sorted.sort((a, b) => a.kind.index.compareTo(b.kind.index));
    return sorted;
  }

  /// 日曜始まりの週リストへ整形。期間開始日までの空きと終了以降は null。
  static List<List<AssetCalendarDaySummary?>> _buildWeeks(
    DateTime start,
    List<AssetCalendarDaySummary> days,
  ) {
    final leadingBlanks = start.weekday % 7;
    final cells = <AssetCalendarDaySummary?>[
      for (var i = 0; i < leadingBlanks; i++) null,
      ...days,
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    return <List<AssetCalendarDaySummary?>>[
      for (var i = 0; i < cells.length; i += 7) cells.sublist(i, i + 7),
    ];
  }
}
