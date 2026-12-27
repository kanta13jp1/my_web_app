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
        // MF値なし: 実績月の線形補間・外挿だけを検証する。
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
      // 完了黒字は10月のみ 50,000。
      expect(review.surplusToInvestmentYearToDate, 50000);
      expect(review.latestCompletedSurplusMonth?.monthKey, '2026-10');
      expect(review.currentPaymentConsistencyDiff, 0);
      // 1〜9月は推定。最初の実績月 (10月) より前なので純資産は最初の
      // 2実績月 (10→11月: -420,974/月) の傾きで外挿、
      // 9月 = 10月実績 + 420,974。収入・支出は実績月平均。
      final september = review.months[8];
      expect(september.hasRecord, isFalse);
      expect(september.hasEstimate, isTrue);
      expect(september.estimatedNetWorth, closeTo(-6565560, 0.01));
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
      const expected = <int, double>{
        1: -7416594, // 2→5月の差額の傾き (+56,373/月) で外挿 + MF -38,416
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
          month.estimatedNetWorth,
          closeTo(entry.value, 3),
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
      // 推定月は実績集計に含めない (収入未追跡のため黒字月なし)。
      expect(review.consecutiveSurplusMonths, 0);
      expect(review.surplusToInvestmentYearToDate, 0);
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

    test('純資産推定: MF値なしなら実績月間は線形補間、1月は最初の2実績月の傾きで外挿',
        () {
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
      const expected = <int, double>{
        1: -7683966, // 2→5月の傾き (+46,788.67/月) で外挿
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
          month.estimatedNetWorth,
          closeTo(entry.value, 3),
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
      // 推定月は実績集計に含めない (収入未追跡のため黒字月なし)。
      expect(review.consecutiveSurplusMonths, 0);
      expect(review.surplusToInvestmentYearToDate, 0);
    });

    test('純資産推定: 最後の実績月より後は最後の2実績月の傾きで外挿', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [
          snap('2026-08', netWorth: -100),
          snap('2026-09', netWorth: -200),
        ],
        asOf: DateTime(2026, 12, 27),
        moneyForwardNetByMonth: const {},
      );
      expect(review.months[9].estimatedNetWorth, closeTo(-300, 0.01));
      expect(review.months[10].estimatedNetWorth, closeTo(-400, 0.01));
      expect(review.months[11].estimatedNetWorth, closeTo(-500, 0.01));
      expect(review.months[6].estimatedNetWorth, closeTo(0, 0.01));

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
      // 収入は推定で上書きされず、不足する純資産・支出だけ推定補完。
      expect(january.estimatedIncome, isNull);
      expect(january.estimatedNetWorth, isNotNull);
      expect(january.estimatedExpense, isNotNull);
      expect(january.missingFields, ['月末残高', '支出']);
      // 支出不明のため黒字判定しない (推定収支は表示専用)。
      expect(january.cashflow, isNull);
      expect(january.isSurplus, isFalse);
      expect(january.estimatedCashflow, isNotNull);
      final september = review.months[8];
      expect(september.income, 416709);
      expect(september.estimatedIncome, isNull);
      // 不足月には収入実額の月も含まれるが、不足項目は月末残高・支出。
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
        ['月末残高', '収入', '支出'],
      );
      // 推定・収入のみ月は連続黒字と投資原資に含めない。
      // 完了黒字は10月 (71,286) と11月 (41,120) のみで、9月で途切れる。
      expect(review.consecutiveSurplusMonths, 2);
      expect(review.eatingOutUnlocked, isFalse);
      expect(review.surplusToInvestmentYearToDate, 71286 + 41120);
      expect(review.latestNetWorth, -7209703);
      expect(review.latestNetWorthMonth?.monthKey, '2026-12');
    });

    test('給与明細実額: 支出不明月が連続黒字を途切れさせる', () {
      final review = const AssetMonthlyCashflowReviewService().build(
        snapshots: [snap('2026-11', netWorth: 0, income: 400000, paid: 300000)],
        asOf: DateTime(2026, 12, 27),
        actualIncomeByMonth: const {
          '2026-08': 500000,
          '2026-09': 500000,
          '2026-10': 500000,
        },
      );
      // 8〜10月は収入実額のみで支出不明のため黒字3か月連続にならない。
      expect(review.consecutiveSurplusMonths, 1);
      expect(review.eatingOutUnlocked, isFalse);
      expect(review.surplusToInvestmentYearToDate, 100000);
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
      // 収入未追跡月は明細実額で埋め、支出実額と合わせて黒字判定できる。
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
    expect(
      noteText,
      contains('推定: マネーフォワード連携口座の月末残高に、未連携分を実績月から補間して加算'),
    );
    expect(noteText, contains('銀行など一部口座のみ'));
    expect(noteText, contains('負債の大半は未連携'));
    expect(noteText, contains('部分カバレッジ'));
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
    expect(find.textContaining('黒字額は株式投資へ'), findsOneWidget);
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
    // 1月行: 収入は給与明細実額、純資産・支出は推定と分けて表示。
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
      find.descendant(of: januaryRow, matching: find.textContaining('支出 ≈')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: januaryRow, matching: find.text('支出未登録')),
      findsOneWidget,
    );
    // データ追加のお願いは不足項目を月ごとに示し、収入不足と誤解させない。
    expect(find.textContaining('1月・9月は月末残高・支出'), findsWidgets);
    expect(
      find.textContaining('2月・3月・4月・5月・6月・7月・8月は月末残高・収入・支出'),
      findsWidgets,
    );
  });
}
