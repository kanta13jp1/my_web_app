import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/services/asset_monthly_cashflow_review_service.dart';
import 'package:my_web_app/services/asset_surplus_investment_store.dart';
import 'package:my_web_app/widgets/asset_monthly_cashflow_review_card.dart';
import 'package:my_web_app/widgets/recurring_fixed_cost_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

AssetLiabilityMonthlySnapshot snap(
  String monthKey, {
  required double netWorth,
  double? income,
  double paid = 0,
  double scheduled = 0,
  double unpaid = 0,
}) {
  return AssetLiabilityMonthlySnapshot(
    monthKey: monthKey,
    savedAt: DateTime(2026, 12, 26),
    positiveAssetTotal: netWorth > 0 ? netWorth : 0,
    liabilityTotal: netWorth < 0 ? -netWorth : 0,
    netWorth: netWorth,
    cashLikeTotal: 0,
    monthlyScheduledPaymentTotal: scheduled,
    monthlyPaidPaymentTotal: paid,
    monthlyUnpaidPaymentTotal: unpaid,
    overduePaymentCount: 0,
    monthlyReceivedIncomeTotal: income,
  );
}

void main() {
  group('AssetMonthlyCashflowReviewService', () {
    test('2026年月次: 欠損月は推定補完し実績集計には含めない', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-10', netWorth: -6986534, income: 400000, paid: 350000),
          snap('2026-11', netWorth: -7407508, income: 400000, paid: 450000),
        ],
        currentMonthSnapshot: snap(
          '2026-12',
          netWorth: -7209703,
          income: 416709,
          paid: 100000,
          scheduled: 269245,
          unpaid: 169245,
        ),
        asOf: DateTime(2026, 12, 26),
      );
      expect(review.months.length, 12);
      expect(review.missingMonths.map((m) => m.month), [
        1,
        2,
        3,
        4,
        5,
        6,
        7,
        8,
        9,
      ]);
      expect(review.latestNetWorth, -7209703);
      expect(review.remainingToGoal, 17209703);
      // 11月赤字で連続黒字は0。当月(進行中)は数えない。
      expect(review.consecutiveSurplusMonths, 0);
      expect(review.eatingOutUnlocked, isFalse);
      // 完了黒字は10月のみ 50,000。
      expect(review.surplusToInvestmentYearToDate, 50000);
      expect(review.latestCompletedSurplusMonth?.monthKey, '2026-10');
      expect(review.currentPaymentConsistencyDiff, 0);
      // 1〜9月は推定。純資産は実績平均月次増減 (-111,584.5/月) で延長、
      // 9月 = 10月実績 - 平均増減。収入・支出は実績月平均。
      final september = review.months[8];
      expect(september.hasRecord, isFalse);
      expect(september.hasEstimate, isTrue);
      expect(september.estimatedNetWorth, closeTo(-6874949.5, 0.01));
      expect(
        september.estimatedIncome,
        closeTo((400000 + 400000 + 416709) / 3, 0.01),
      );
      expect(
        september.estimatedExpense,
        closeTo((350000 + 450000 + 100000) / 3, 0.01),
      );
      // 推定は実績集計に含めない (連続黒字・投資原資は上記のまま)。
      expect(review.consecutiveSurplusMonths, 0);
      expect(review.surplusToInvestmentYearToDate, 50000);
    });

    test('黒字3か月連続(完了月)で外食解禁、未追跡で途切れる', () {
      final base = [
        snap('2026-08', netWorth: 0, income: 300000, paid: 200000),
        snap('2026-09', netWorth: 0, income: 300000, paid: 200000),
        snap('2026-10', netWorth: 0, income: 300000, paid: 200000),
        snap('2026-11', netWorth: 0, income: 300000, paid: 200000),
      ];
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: base,
        asOf: DateTime(2026, 12, 26),
      );
      expect(review.consecutiveSurplusMonths, 4);
      expect(review.eatingOutUnlocked, isTrue);

      final broken = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          ...base.take(3),
          snap('2026-11', netWorth: 0, paid: 200000), // 収入未追跡
        ],
        asOf: DateTime(2026, 12, 26),
      );
      expect(broken.consecutiveSurplusMonths, 0);
      expect(broken.eatingOutUnlocked, isFalse);
    });

    test('長期スパン: 必要月平均と実績平均、追跡月数の明示', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-11', netWorth: -7209703, income: 400000, paid: 300000),
        ],
        asOf: DateTime(2026, 12, 26),
        categoryExpenses: {'食費': 30000, '住居': 63000},
      );
      expect(review.horizons.map((h) => h.label), [
        '3か月',
        '半年',
        '1年',
        '3年',
        '5年',
        '10年',
      ]);
      final tenYears = review.horizons.last;
      expect(tenYears.requiredMonthlySurplus, closeTo(17209703 / 120, 0.01));
      expect(tenYears.trackedMonths, 1);
      expect(tenYears.averageMonthlyCashflow, 100000);
      expect(review.categoryExpenses.first.category, '住居');
    });

    test('監査対応: 当月は現在値+給料サイクル連携で推定にならない', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-10', netWorth: -6986534),
          snap('2026-11', netWorth: -7406162),
        ],
        asOf: DateTime(2026, 12, 26),
        currentNetWorth: -7209703,
        salaryCycleIncome: 416709,
        salaryCycleExpense: 71832,
        surplusUnpaidTotal: 266409,
        surplusUnpaidBreakdown: [
          AssetUnpaidPaymentBreakdownEntry(
            accountName: 'au',
            paymentDate: DateTime(2026, 12, 25),
            amount: 30757,
            outsideScheduleTable: true,
          ),
        ],
      );
      final december = review.currentMonth!;
      expect(december.netWorth, -7209703);
      expect(december.netWorthIsCurrentValue, isTrue);
      expect(december.hasEstimate, isFalse);
      expect(december.fromSalaryCycle, isTrue);
      expect(december.cashflow, 344877);
      expect(review.latestNetWorth, -7209703);
      expect(
        review.missingMonths.map((m) => m.month),
        [1, 2, 3, 4, 5, 6, 7, 8, 9],
      );
      // 進行中は連続黒字に数えない。
      expect(review.consecutiveSurplusMonths, 0);
      expect(review.surplusUnpaidTotal, 266409);
    });

    test('監査対応: サブスク名目日が休業日なら実引落日を併記', () {
      const cost = AssetRecurringFixedCost(
        id: 'anthropic',
        name: 'Anthropic',
        amount: 30000,
        paymentDay: 26,
      );
      // 2026-12-26 は土曜 → 実引落は 12/28 (月)。
      final adjusted = RecurringFixedCostCard.adjustedDebitDate(
        cost,
        reference: DateTime(2026, 12, 26),
      );
      expect(adjusted, DateTime(2026, 12, 28));
      expect(
        RecurringFixedCostCard.subtitleFor(
          cost,
          const {},
          reference: DateTime(2026, 12, 26),
        ),
        contains('今月は休業日のため12/28引落'),
      );
    });
  });

  group('AssetSurplusInvestmentStore', () {
    test('記録の保存と読み戻し', () async {
      SharedPreferences.setMockInitialValues({});
      const store = AssetSurplusInvestmentStore.forOwner('user-1');
      await store.saveRecord(
        AssetSurplusInvestmentRecord(
          monthKey: '2026-10',
          amount: 50000,
          recordedAt: DateTime(2026, 12, 26),
        ),
      );
      final loaded = await store.load();
      expect(loaded['2026-10']?.amount, 50000);
    });
  });

  testWidgets('カード表示: 目標・外食禁止・推定補完・長期スパン', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final review = const AssetMonthlyCashflowReviewService().build(
      snapshots: [
        snap('2026-10', netWorth: -6986534, income: 400000, paid: 350000),
        snap('2026-11', netWorth: -7407508, income: 400000, paid: 450000),
      ],
      currentMonthSnapshot: snap(
        '2026-12',
        netWorth: -7209703,
        income: 416709,
        paid: 100000,
        scheduled: 269245,
        unpaid: 169245,
      ),
      asOf: DateTime(2026, 12, 26),
      categoryExpenses: {'住居': 63000},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AssetMonthlyCashflowReviewCard(
              review: review,
              ownerId: 'user-1',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('月次キャッシュフロー見直し'), findsOneWidget);
    expect(find.textContaining('外食：禁止中'), findsOneWidget);
    expect(find.textContaining('推定補完'), findsOneWidget);
    expect(find.textContaining('データ追加のお願い'), findsOneWidget);
    expect(find.textContaining('長期スパンで見直す'), findsOneWidget);
    expect(find.textContaining('黒字額は株式投資へ'), findsOneWidget);
    expect(
      find.byKey(const Key('asset_monthly_review_goal_chart')),
      findsOneWidget,
    );
  });
}
