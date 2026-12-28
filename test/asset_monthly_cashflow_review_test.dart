import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/services/asset_monthly_cashflow_review_service.dart';
import 'package:my_web_app/services/asset_salary_reconciliation_service.dart';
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
        // MF値なし: 実績月の線形補間と範囲外の横置きを検証する。
        moneyForwardNetByMonth: const {},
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
      // 10月は前月実額なし、11月は純資産減少、12月は進行中。
      expect(review.surplusToInvestmentYearToDate, 0);
      expect(review.latestCompletedSurplusMonth, isNull);
      expect(review.currentPaymentConsistencyDiff, 0);
      // 1〜9月は10月の純資産実額を横置き。収入・支払済返済等は実績月平均。
      final september = review.months[8];
      expect(september.hasRecord, isFalse);
      expect(september.hasEstimate, isTrue);
      expect(september.estimatedNetWorth, closeTo(-6986534, 0.01));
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
      expect(review.surplusToInvestmentYearToDate, 0);
    });

    test('調整額は純資産増減から返済後残りを引き、推定月・翌月・進行中は算出しない', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-10', netWorth: -6986534, income: 421286, paid: 350000),
          snap('2026-11', netWorth: -7407508, income: 491120, paid: 450000),
        ],
        currentMonthSnapshot: snap(
          '2026-12',
          netWorth: -7209703,
          income: 416709,
          paid: 100000,
        ),
        asOf: DateTime(2026, 12, 27),
      );
      final november = review.months[10];
      expect(november.previousNetWorth, -6986534);
      expect(november.netWorthChange, -420974);
      expect(november.cashflow, 41120);
      expect(november.adjustment, -462094);
      expect(november.isSurplus, isFalse);
      expect(review.months[8].hasEstimate, isTrue);
      expect(review.months[9].previousNetWorth, isNull);
      for (final i in [8, 9, 11]) {
        final month = review.months[i];
        expect(month.netWorthChange, isNull, reason: month.monthKey);
        expect(month.adjustment, isNull, reason: month.monthKey);
        expect(month.isSurplus, isFalse, reason: month.monthKey);
      }
    });

    test('返済後残りが負でも純資産増加なら黒字、投資原資には増加分だけを足す', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-08', netWorth: 100),
          snap('2026-09', netWorth: 150),
          snap('2026-10', netWorth: 100, income: 300, paid: 200),
          snap('2026-11', netWorth: 180, income: 200, paid: 300),
        ],
        asOf: DateTime(2026, 12, 27),
      );
      final september = review.months[8];
      expect(september.isSurplus, isTrue);
      expect(september.adjustment, isNull);
      expect(review.months[9].isSurplus, isFalse);
      final november = review.months[10];
      expect(november.cashflow, -100);
      expect(november.netWorthChange, 80);
      expect(november.adjustment, 180);
      expect(november.isSurplus, isTrue);
      expect(review.consecutiveSurplusMonths, 1);
      expect(review.surplusToInvestmentYearToDate, 130);
      expect(review.latestCompletedSurplusMonth?.monthKey, '2026-11');
    });

    test('純資産推定: 1月のMF残高には最初の基準月である5月の差額を加える', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-05', netWorth: -7123005),
          snap('2026-10', netWorth: -7556043),
        ],
        asOf: DateTime(2026, 12, 27),
      );
      // 5月と10月の差額は異なる。1月は -38,416 + (-6,778,879)。
      final january = review.months.first;
      expect(january.netWorthEstimateFromMoneyForward, isTrue);
      expect(january.estimatedNetWorth, -6817295);
      expect(january.netWorth, isNull);
    });

    test('純資産推定: MF月末残高+実績月との差額の補間 (既定MF値)', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-02', netWorth: -7637178),
          snap('2026-05', netWorth: -7496812),
          snap('2026-10', netWorth: -7556043),
          snap('2026-11', netWorth: -7406162),
        ],
        currentMonthSnapshot: snap('2026-12', netWorth: -7316516),
        asOf: DateTime(2026, 12, 27),
      );
      // 差額の基準月: 2月 -7,321,805 / 5月 -7,152,686 / 10月 -7,098,528
      // (実績 − MF)。11・12月はMF値が無いため基準月にならない。
      const expected = <int, int>{
        1: -7360221, // 2月の差額 -7,321,805 を横置き + MF -38,416
        3: -7571954,
        4: -7539394,
        6: -7264575, // 5→10月の差額の傾き (+10,831.6/月) で補間 + MF
        7: -7230012,
        8: -7611460,
        9: -7494176,
      };
      for (final entry in expected.entries) {
        final month = review.months[entry.key - 1];
        expect(month.netWorth, isNull, reason: '${entry.key}月');
        expect(month.hasEstimate, isTrue, reason: '${entry.key}月');
        expect(
          month.netWorthEstimateFromMoneyForward,
          isTrue,
          reason: '${entry.key}月',
        );
        expect(
          month.estimatedNetWorth!.round(),
          entry.value,
          reason: '${entry.key}月',
        );
      }
      // 実績月は実績のまま推定を持たない (MF値は実績に書き込まない)。
      for (final m in [2, 5, 10, 11, 12]) {
        final month = review.months[m - 1];
        expect(month.netWorth, isNotNull, reason: '$m月');
        expect(month.estimatedNetWorth, isNull, reason: '$m月');
        expect(month.displayNetWorth, month.netWorth, reason: '$m月');
      }
      expect(review.months[1].netWorth, -7637178);
      expect(review.months[9].netWorth, -7556043);
      expect(review.latestNetWorth, -7316516);
      // 収入未追跡でも10→11月の純資産増加は判定対象。12月は進行中。
      expect(review.consecutiveSurplusMonths, 1);
      expect(review.surplusToInvestmentYearToDate, 149881);
    });

    test('純資産推定: MF値が無い月は基準月1つなら差額横置き、他は線形補間', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [snap('2026-10', netWorth: -7556043)],
        asOf: DateTime(2026, 12, 27),
      );
      // 基準月は10月のみ (差額 -7,098,528) → 差額横置き + 9月MF -384,816。
      final september = review.months[8];
      expect(september.netWorthEstimateFromMoneyForward, isTrue);
      expect(september.estimatedNetWorth, closeTo(-7483344, 0.01));
      // 11月はMF値が無いため実績月の推定 (実績1か月なので横置き) に戻る。
      final november = review.months[10];
      expect(november.netWorthEstimateFromMoneyForward, isFalse);
      expect(november.estimatedNetWorth, closeTo(-7556043, 0.01));
    });

    test('純資産推定: MF値なしなら実績月間は線形補間、1月は最初の実績値を横置き', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-02', netWorth: -7637178),
          snap('2026-05', netWorth: -7496812),
          snap('2026-10', netWorth: -7556043),
          snap('2026-11', netWorth: -7406162),
        ],
        currentMonthSnapshot: snap('2026-12', netWorth: -7316516),
        asOf: DateTime(2026, 12, 27),
        moneyForwardNetByMonth: const {},
      );
      expect(
        review.months.any((m) => m.netWorthEstimateFromMoneyForward),
        isFalse,
      );
      const expected = <int, int>{
        1: -7637178, // 最初の実績月である2月の純資産を横置き
        3: -7590389,
        4: -7543601,
        6: -7508658, // 5→10月の傾き (-11,846.2/月) で補間
        7: -7520504,
        8: -7532351,
        9: -7544197,
      };
      for (final entry in expected.entries) {
        final month = review.months[entry.key - 1];
        expect(month.netWorth, isNull, reason: '${entry.key}月');
        expect(month.hasEstimate, isTrue, reason: '${entry.key}月');
        expect(
          month.estimatedNetWorth!.round(),
          entry.value,
          reason: '${entry.key}月',
        );
      }
      // 実績月は推定を持たない (実績をそのまま表示)。
      for (final m in [2, 5, 10, 11, 12]) {
        final month = review.months[m - 1];
        expect(month.netWorth, isNotNull, reason: '$m月');
        expect(month.estimatedNetWorth, isNull, reason: '$m月');
        expect(month.displayNetWorth, month.netWorth, reason: '$m月');
      }
      expect(review.latestNetWorth, -7316516);
      // 実額同士の10→11月だけが完了月の純資産増加。
      expect(review.consecutiveSurplusMonths, 1);
      expect(review.surplusToInvestmentYearToDate, 149881);
    });

    test('純資産推定: 実績月の範囲外は最も近い実績値を横置き', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-08', netWorth: -100),
          snap('2026-09', netWorth: -200),
        ],
        asOf: DateTime(2026, 12, 27),
        moneyForwardNetByMonth: const {},
      );
      expect(review.months[9].estimatedNetWorth, closeTo(-200, 0.01));
      expect(review.months[10].estimatedNetWorth, closeTo(-200, 0.01));
      expect(review.months[11].estimatedNetWorth, closeTo(-200, 0.01));
      expect(review.months[6].estimatedNetWorth, closeTo(-100, 0.01));

      final single = const AssetMonthlyCashflowReviewService().build(
        snapshots: [snap('2026-06', netWorth: -5000)],
        asOf: DateTime(2026, 12, 27),
        moneyForwardNetByMonth: const {},
      );
      // 実績1か月なら横置き。
      expect(single.months[0].estimatedNetWorth, -5000);
      expect(single.months[11].estimatedNetWorth, -5000);

      final none = const AssetMonthlyCashflowReviewService().build(
        snapshots: const [],
        asOf: DateTime(2026, 12, 27),
      );
      expect(none.months.every((m) => m.estimatedNetWorth == null), isTrue);
    });

    test('MF残高と純資産実績の重なる月がなければ実績から横置きする', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [snap('2026-11', netWorth: -7406162)],
        currentMonthSnapshot: snap('2026-12', netWorth: -7316516),
        asOf: DateTime(2026, 12, 27),
      );
      expect(
        review.months.any((m) => m.netWorthEstimateFromMoneyForward),
        isFalse,
      );
      // 基準月がないためMF残高単体は使わず、最も近い実績値を横置きする。
      expect(review.months[8].netWorth, isNull);
      expect(review.months[8].estimatedNetWorth, -7406162);
      expect(review.months.first.estimatedNetWorth, -7406162);
    });

    test('最後の基準月より後はMF差額を横置きし、MFなしなら実績を横置きする', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-02', netWorth: -7637178),
          snap('2026-05', netWorth: -7496812),
        ],
        asOf: DateTime(2026, 12, 27),
      );
      // 6月以降は5月の差額 -7,152,686 を横置き + 各月MF残高。
      expect(review.months[5].netWorthEstimateFromMoneyForward, isTrue);
      expect(review.months[5].estimatedNetWorth!.round(), -7275407);
      expect(review.months[9].netWorthEstimateFromMoneyForward, isTrue);
      expect(review.months[9].estimatedNetWorth!.round(), -7610201);
      final november = review.months[10];
      expect(november.netWorthEstimateFromMoneyForward, isFalse);
      expect(november.estimatedNetWorth, -7496812);
    });

    test('非有限のMF残高と不正キーを除外し、キーの前後の空白を除く', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [snap('2026-10', netWorth: -7556043)],
        asOf: DateTime(2026, 12, 27),
        moneyForwardNetByMonth: const {
          '2026-07': double.nan,
          '2026-08': double.infinity,
          ' 2026-09 ': -384816,
          '2026-9': -1,
          '2026-10': -457515,
        },
      );
      final september = review.months[8];
      expect(september.netWorthEstimateFromMoneyForward, isTrue);
      expect(september.estimatedNetWorth!.round(), -7483344);
      for (final month in review.months.sublist(6, 8)) {
        expect(month.netWorthEstimateFromMoneyForward, isFalse);
        expect(month.estimatedNetWorth, -7556043);
      }
      for (final month in review.months) {
        expect(month.estimatedNetWorth?.isFinite ?? true, isTrue);
      }
    });

    test('純資産増減ゼロも黒字に含め、3か月連続で外食解禁、実額欠損で途切れる', () {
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
      // 8月は前月実額なし。9〜11月は純資産増減ゼロで3か月連続。
      expect(review.months[7].isSurplus, isFalse);
      expect(review.months[8].netWorthChange, 0);
      expect(review.consecutiveSurplusMonths, 3);
      expect(review.eatingOutUnlocked, isTrue);
      expect(review.surplusToInvestmentYearToDate, 0);

      final broken = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          ...base.take(2),
          base.last, // 10月の実額が欠損し、11月の純資産増減も算出不可。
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
      // 進行中は連続黒字に数えない。
      expect(review.consecutiveSurplusMonths, 0);
      expect(review.surplusUnpaidTotal, 266409);
    });

    test('給与明細実額: スナップショット無し月は収入実額+他項目推定', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-10', netWorth: -6986534, income: 421286, paid: 350000),
          snap('2026-11', netWorth: -7407508, income: 491120, paid: 450000),
        ],
        currentMonthSnapshot: snap(
          '2026-12',
          netWorth: -7209703,
          income: 416709,
          paid: 100000,
          scheduled: 269245,
          unpaid: 169245,
        ),
        asOf: DateTime(2026, 12, 27),
        // 2026年1〜4・9月は給与明細だけ登録済み (スナップショット無し)。
        actualIncomeByMonth: const {
          '2026-01': 484955,
          '2026-02': 415547,
          '2026-03': 415547,
          '2026-04': 427526,
          '2026-09': 416709,
        },
      );
      final january = review.months[0];
      expect(january.income, 484955);
      expect(january.incomeFromPayslip, isTrue);
      // 収入は推定で上書きされず、不足する純資産・支払済返済等だけ推定補完。
      expect(january.estimatedIncome, isNull);
      expect(january.estimatedNetWorth, isNotNull);
      expect(january.estimatedExpense, isNotNull);
      expect(january.missingFields, ['月末残高', '支払済返済等']);
      // 純資産実額がないため黒字判定しない (推定値は表示専用)。
      expect(january.cashflow, isNull);
      expect(january.isSurplus, isFalse);
      expect(january.estimatedCashflow, isNotNull);
      final september = review.months[8];
      expect(september.income, 416709);
      expect(september.estimatedIncome, isNull);
      // 収入実額がある月の不足項目は月末残高・支払済返済等。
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
      expect(
        review.missingMonths.firstWhere((m) => m.month == 5).missingFields,
        ['月末残高', '収入', '支払済返済等'],
      );
      // 10月は前月実額なし。11月は返済後残りが正でも純資産は減少。
      expect(review.consecutiveSurplusMonths, 0);
      expect(review.eatingOutUnlocked, isFalse);
      expect(review.surplusToInvestmentYearToDate, 0);
      expect(review.latestNetWorth, -7209703);
      expect(review.latestNetWorthMonth?.monthKey, '2026-12');
    });

    test('給与明細実額: 前月の純資産実額がない月は連続黒字に含めない', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [snap('2026-11', netWorth: 0, income: 400000, paid: 300000)],
        asOf: DateTime(2026, 12, 27),
        actualIncomeByMonth: const {
          '2026-08': 500000,
          '2026-09': 500000,
          '2026-10': 500000,
        },
      );
      // 10月は収入実額のみ。11月も前月比純資産増減を算出できない。
      expect(review.consecutiveSurplusMonths, 0);
      expect(review.eatingOutUnlocked, isFalse);
      expect(review.surplusToInvestmentYearToDate, 0);
    });

    test('給与明細実額: スナップショット収入と二重計上しない', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          // 10月はスナップショット収入 (受取済み合計) あり。
          snap('2026-10', netWorth: 0, income: 421286, paid: 350000),
          // 11月はスナップショット収入未追跡、支出実額あり。
          snap('2026-11', netWorth: 0, paid: 450000),
        ],
        asOf: DateTime(2026, 12, 27),
        actualIncomeByMonth: const {
          '2026-10': 421286,
          '2026-11': 491120,
          '2026-12': 416709,
        },
        salaryCycleIncome: 416709,
        salaryCycleExpense: 71832,
        currentNetWorth: -7209703,
      );
      final october = review.months[9];
      // 合算 (842,572) せずスナップショット収入を正とする。
      expect(october.income, 421286);
      expect(october.incomeFromPayslip, isFalse);
      final november = review.months[10];
      // 明細実額で収入を補完。黒字判定は10→11月の純資産増減ゼロによる。
      expect(november.income, 491120);
      expect(november.incomeFromPayslip, isTrue);
      expect(november.cashflow, 41120);
      expect(november.isSurplus, isTrue);
      // 当月は給料サイクル連携を優先し、明細実額と二重にしない。
      final december = review.currentMonth!;
      expect(december.income, 416709);
      expect(december.fromSalaryCycle, isTrue);
      expect(december.incomeFromPayslip, isFalse);
      // 長期スパンの追跡月は10・11・12月の3か月。
      expect(review.horizons.first.trackedMonths, 3);
    });

    test('actualIncomeByMonth: 両テーブル同日・FK連携は1回だけ数える', () {
      final totals = AssetSalaryReconciliationService.actualIncomeByMonth(
        payslipRows: [
          {'id': 'p-jan', 'pay_date': '2026-01-25', 'net_amount': 484955},
          {'id': 'p-dec', 'pay_date': '2026-12-25', 'net_amount': 416709},
          // 未来日・却下・0円は除外。
          {'id': 'p-future', 'pay_date': '2027-01-25', 'net_amount': 416709},
          {
            'id': 'p-rejected',
            'pay_date': '2026-06-25',
            'net_amount': 416209,
            'review_status': 'rejected',
          },
          {'id': 'p-zero', 'pay_date': '2026-07-25', 'net_amount': 0},
        ],
        payslipSalaryIncomes: [
          // 1月は payslip_id 連携、12月は同日登録のため二重に数えない。
          {
            'id': 's-jan',
            'pay_date': '2026-01-25',
            'amount': 484955,
            'payslip_id': 'p-jan',
          },
          {'id': 's-dec', 'pay_date': '2026-12-25', 'amount': 416709},
          // 2月は salary_incomes のみ。未受取は除外。
          {'id': 's-feb', 'pay_date': '2026-02-25', 'amount': 415547},
          {
            'id': 's-mar',
            'pay_date': '2026-03-25',
            'amount': 415547,
            'received': false,
          },
          // 同一テーブル同日の賞与は別収入として合算する。
          {'id': 's-feb-bonus', 'pay_date': '2026-02-25', 'amount': 100000},
          // 非有限・負数は除外。
          {'id': 's-nan', 'pay_date': '2026-04-25', 'amount': double.nan},
          {'id': 's-neg', 'pay_date': '2026-05-25', 'amount': -1},
        ],
        asOf: DateTime(2026, 12, 27),
      );
      expect(totals, {
        '2026-01': 484955.0,
        '2026-02': 515547.0,
        '2026-12': 416709.0,
      });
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
    // 既定MF値で10月が差額の基準月になり、MF基準の推定方法を明示する。
    final note = find.byKey(const Key('asset_monthly_review_estimate_note'));
    expect(note, findsOneWidget);
    final noteText = tester.widget<Text>(note).data!;
    expect(noteText, contains('マネーフォワード（MF）連携口座の月末残高'));
    expect(noteText, contains('差額を加算'));
    expect(noteText, contains('範囲外では最も近い基準月の差額をそのまま使用'));
    expect(noteText, contains('最も近い実績月の純資産額をそのまま使用'));
    expect(noteText, isNot(contains('外挿')));
    expect(noteText, contains('負債の大半が未連携'));
    expect(noteText, contains('MF残高単体は総純資産ではありません'));
    // MF値が無い月のフォールバック (線形補間) も説明する。
    expect(find.textContaining('線形補間'), findsOneWidget);
    expect(find.textContaining('平均月次増減'), findsNothing);
    expect(
      find.byKey(const Key('asset_monthly_review_estimate_legend')),
      findsOneWidget,
    );
    expect(find.text('推定（破線）'), findsOneWidget);
    expect(find.textContaining('データ追加のお願い'), findsOneWidget);
    expect(find.textContaining('長期スパンで見直す'), findsOneWidget);
    expect(find.textContaining('純資産増加合計'), findsOneWidget);
    expect(find.textContaining('純資産増減'), findsWidgets);
    expect(find.textContaining('返済後残り'), findsWidgets);
    expect(find.textContaining('調整額'), findsWidgets);
    expect(find.text('カテゴリ別支出（当給料サイクル）'), findsOneWidget);
    expect(
      find.byKey(const Key('asset_monthly_review_goal_chart')),
      findsOneWidget,
    );
  });

  testWidgets('カード表示: MF値なしなら線形補間の説明だけを出す', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final review = const AssetMonthlyCashflowReviewService().build(
      snapshots: [
        snap('2026-10', netWorth: -6986534, income: 400000, paid: 350000),
        snap('2026-11', netWorth: -7407508, income: 400000, paid: 450000),
      ],
      asOf: DateTime(2026, 12, 26),
      moneyForwardNetByMonth: const {},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AssetMonthlyCashflowReviewCard(review: review),
          ),
        ),
      ),
    );
    await tester.pump();
    final noteText = tester
        .widget<Text>(
          find.byKey(const Key('asset_monthly_review_estimate_note')),
        )
        .data!;
    expect(noteText, contains('線形補間'));
    expect(noteText, contains('最も近い実績月の純資産額をそのまま使用'));
    expect(noteText, isNot(contains('差額')));
    expect(noteText, isNot(contains('マネーフォワード')));
    expect(
      find.byKey(const Key('asset_monthly_review_estimate_legend')),
      findsOneWidget,
    );
  });

  testWidgets('カード表示: 収入実額月は実額表示し不足項目を分けて示す', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final review = const AssetMonthlyCashflowReviewService().build(
      snapshots: [
        snap('2026-10', netWorth: -6986534, income: 421286, paid: 350000),
        snap('2026-11', netWorth: -7407508, income: 491120, paid: 450000),
      ],
      currentMonthSnapshot: snap(
        '2026-12',
        netWorth: -7209703,
        income: 416709,
        paid: 100000,
        scheduled: 269245,
        unpaid: 169245,
      ),
      asOf: DateTime(2026, 12, 27),
      actualIncomeByMonth: const {'2026-01': 484955, '2026-09': 416709},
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
    // 1月行: 収入は給与明細実額、純資産・支払済返済等は推定と分けて表示。
    final januaryRow = find.byKey(
      const Key('asset_monthly_review_row_2026-01'),
    );
    expect(
      find.descendant(
        of: januaryRow,
        matching: find.textContaining('収入 ¥484955（給与明細実額）'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: januaryRow,
        matching: find.textContaining('支払済返済等 ≈'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: januaryRow,
        matching: find.text('判定対象外'),
      ),
      findsOneWidget,
    );
    // データ追加のお願いは不足項目を月ごとに示し、収入不足と誤解させない。
    expect(find.textContaining('1月・9月は月末残高・支払済返済等'), findsWidgets);
    expect(
      find.textContaining('2月・3月・4月・5月・6月・7月・8月は月末残高・収入・支払済返済等'),
      findsWidgets,
    );
  });
}
