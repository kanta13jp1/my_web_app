import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/services/asset_debt_discipline_monitor.dart';
import 'package:my_web_app/services/asset_liability_planning_service.dart';

void main() {
  const planner = AssetLiabilityPlanningService();
  const monitor = AssetDebtDisciplineMonitor();
  final baseDate = DateTime(2026, 6, 1);

  String debtId(AssetLiabilityWorkbook workbook, String name) {
    return workbook.debtMasterRows.firstWhere((row) => row.name == name).id;
  }

  group('AssetDebtDisciplineMonitor — 誓約① 追加借入ゼロ', () {
    test('flags new borrowing on a loan that grew beyond interest', () {
      // モビット 前月10万→今月20万、返済5千。利息3千 → 新規利用 約10.2万。
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{'bank': 500000, 'モビット': -200000},
        baseDate: baseDate,
        monthlyPaymentOverrides: const <String, double>{'モビット': 5000},
      );
      final id = debtId(workbook, 'モビット');

      final report = monitor.evaluate(
        workbook: workbook,
        priorBalancesByAccountId: <String, double>{id: 100000},
      );

      expect(report.newBorrowingViolations, hasLength(1));
      expect(report.revolvingCardViolations, isEmpty); // cardLoan は一括対象外
      expect(report.zeroNewBorrowingAchieved, isFalse);
      expect(report.newBorrowingViolations.single.amount > 90000, isTrue);
      expect(
        report.newBorrowingViolations.single.problem.contains('追加借入の可能性'),
        isTrue,
      );
      expect(
        report.newBorrowingViolations.single.problem,
        contains('未照合の候補'),
      );
      expect(
        report.newBorrowingViolations.single.problem,
        contains('確定ではありません'),
      );
      expect(
        report.newBorrowingViolations.single.problem,
        isNot(contains('発生しました')),
      );
      expect(
        report.newBorrowingViolations.single.problem,
        isNot(contains('誓約に反しています')),
      );
      expect(report.hasPriorMonthData, isTrue);
    });

    test('does NOT flag interest-only growth as new borrowing', () {
      // 残高がほぼ利息分だけ増えた（新規利用なし）→ 違反にしない。
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{'bank': 500000, 'モビット': -200500},
        baseDate: baseDate,
        monthlyPaymentOverrides: const <String, double>{'モビット': 2000},
      );
      final id = debtId(workbook, 'モビット');

      final report = monitor.evaluate(
        workbook: workbook,
        priorBalancesByAccountId: <String, double>{id: 200000},
      );

      expect(report.newBorrowingViolations, isEmpty);
    });

    test('does NOT flag a loan being paid down with no new usage', () {
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{'bank': 500000, 'モビット': -150000},
        baseDate: baseDate,
        monthlyPaymentOverrides: const <String, double>{'モビット': 50000},
      );
      final id = debtId(workbook, 'モビット');

      final report = monitor.evaluate(
        workbook: workbook,
        priorBalancesByAccountId: <String, double>{id: 200000},
      );

      expect(report.isCompliant, isTrue);
      expect(report.zeroNewBorrowingAchieved, isTrue);
    });

    test(
      'does NOT flag unpaid loan rows as new borrowing when balance has not increased (e.g. 72,314 yen false positive bug)',
      () {
        // モビット 残高1,450,000円 (前月と同じ)、未返済、返済予定額40,000円、利息約18,000円
        // 従前のバグでは (balance - prior) + payment - interest = 0 + 40000 - 18000 = 22,000円 が新規借入と誤検知されていた。
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'モビット': -1450000,
          },
          baseDate: baseDate,
          monthlyPaymentOverrides: const <String, double>{'モビット': 40000},
        );
        final id = debtId(workbook, 'モビット');

        final report = monitor.evaluate(
          workbook: workbook,
          priorBalancesByAccountId: <String, double>{id: 1450000},
        );

        expect(report.newBorrowingViolations, isEmpty);
        expect(report.zeroNewBorrowingAchieved, isTrue);
        expect(report.totalNewBorrowing, 0.0);
      },
    );
  });

  for (final currentBalance in [200000.0, 190000.0]) {
    test('detects borrowing offset by a paid loan at $currentBalance', () {
      // 支払日15日の返済が「前月末より後・基準日まで」に発生したケースとして
      // 基準日を 6/20（給料日サイクル 5/25〜6/24、返済日は 6/15）に置く。
      // 基準日が返済日より前だと、未発生の返済は足し戻し対象にならない。
      final workbook = planner.buildWorkbook(
        latestSnapshot: <String, double>{
          'bank': 500000,
          'モビット': -currentBalance,
        },
        baseDate: DateTime(2026, 6, 20),
        salaryDay: 25,
        monthlyPaymentOverrides: const <String, double>{'モビット': 50000},
        paidAccountNames: const <String>{'モビット'},
        actualPaymentAmounts: const <String, double>{'モビット': 40000},
      );
      final row = workbook.debtMasterRows.firstWhere((r) => r.name == 'モビット');
      expect(row.paid, isTrue);
      final report = monitor.evaluate(
        workbook: workbook,
        priorBalancesByAccountId: <String, double>{row.id: 200000},
      );
      expect(report.newBorrowingViolations, hasLength(1));
      expect(
        report.totalNewBorrowing,
        closeTo(
          currentBalance - 200000 + 40000 - row.monthlyInterestEstimate,
          0.01,
        ),
      );
    });
  }

  group('AssetDebtDisciplineMonitor — 基準残高へ反映済みの返済の二重計上防止', () {
    test(
      'does NOT flag a paid loan whose payment already sits inside the prior month-end baseline',
      () {
        // 給料日25日・支払日27日のローンは、12/6 時点のサイクル (11/25〜12/24)
        // の返済が 11/27 に発生する。前月末残高 (11月のスナップショット) は
        // その返済を反映済みのため、残高不変でも返済額を足し戻してはならない。
        // 足し戻すと (15,000 − 利息約12,083) が追加借入として誤検知される。
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'じぶんローン': -1000000,
          },
          baseDate: DateTime(2026, 12, 6),
          salaryDay: 25,
          monthlyPaymentOverrides: const <String, double>{'じぶんローン': 15000},
          actualPaymentAmounts: const <String, double>{'じぶんローン': 15000},
          paidAccountNames: const <String>{'じぶんローン'},
        );
        final row =
            workbook.debtMasterRows.firstWhere((r) => r.name == 'じぶんローン');
        expect(row.paid, isTrue);
        expect(row.paymentDate, DateTime(2026, 11, 27));

        final report = monitor.evaluate(
          workbook: workbook,
          priorBalancesByAccountId: <String, double>{row.id: 1000000},
        );

        expect(report.newBorrowingViolations, isEmpty);
        expect(report.zeroNewBorrowingAchieved, isTrue);
        expect(report.totalNewBorrowing, 0.0);
      },
    );

    test(
      'still flags re-borrowing when the paid payment occurred after the prior month-end',
      () {
        // 支払日15日のローン: 6/20 時点のサイクル (5/25〜6/24) の返済は 6/15 で
        // 前月末 (5/31) より後。返済済みなのに残高が前月末より増えているのは
        // 相殺しきれない新規利用 = 再借入として検出する。
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'モビット': -210000,
          },
          baseDate: DateTime(2026, 6, 20),
          salaryDay: 25,
          monthlyPaymentOverrides: const <String, double>{'モビット': 50000},
          actualPaymentAmounts: const <String, double>{'モビット': 40000},
          paidAccountNames: const <String>{'モビット'},
        );
        final row = workbook.debtMasterRows.firstWhere((r) => r.name == 'モビット');
        expect(row.paid, isTrue);
        expect(row.paymentDate, DateTime(2026, 6, 15));

        final report = monitor.evaluate(
          workbook: workbook,
          priorBalancesByAccountId: <String, double>{row.id: 200000},
        );

        expect(report.newBorrowingViolations, hasLength(1));
        expect(
          report.totalNewBorrowing,
          closeTo(210000 - 200000 + 40000 - row.monthlyInterestEstimate, 0.01),
        );
      },
    );
  });

  group('AssetDebtDisciplineMonitor — 誓約② 新規利用分は25日に全額返済', () {
    test('does not flag an existing revolving balance paid at the minimum', () {
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 500000,
          'ファミペイ': -100000,
        },
        baseDate: baseDate,
        revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
          'famipay_card': AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 5000,
          ),
        },
      );

      final report = monitor.evaluate(workbook: workbook);

      expect(report.revolvingCardViolations, isEmpty);
      expect(report.newUsageRepaymentAchieved, isTrue);
      expect(report.totalCarriedOver, greaterThan(0));
    });

    test('accepts minimum payment plus all imported new usage on the 25th', () {
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 500000,
          'ファミペイ': -130000,
        },
        baseDate: baseDate,
        revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
          'famipay_card': AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 5000,
          ),
        },
        cardStatementLines: const <AssetLiabilityCardStatementLine>[
          AssetLiabilityCardStatementLine(
            id: 'line_1',
            billingAccountId: 'famipay_card',
            billingAccountName: 'ファミペイ',
            postedAt: null,
            description: '当月利用',
            amount: 30000,
          ),
        ],
      );

      final row = workbook.debtMasterRows.singleWhere(
        (row) => row.id == 'famipay_card',
      );
      final report = monitor.evaluate(workbook: workbook);

      expect(row.scheduledPaymentAmount, 35000);
      expect(row.paymentDay, 25);
      expect(report.revolvingCardViolations, isEmpty);
    });

    test('flags an actual payment that does not cover all new usage', () {
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 500000,
          'ファミペイ': -130000,
        },
        baseDate: baseDate,
        revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
          'famipay_card': AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 5000,
            newUsageAmount: 30000,
          ),
        },
        actualPaymentAmounts: const <String, double>{'famipay_card': 20000},
        paidAccountNames: const <String>{'famipay_card'},
      );

      final report = monitor.evaluate(workbook: workbook);
      final violation = report.revolvingCardViolations.single;

      expect(violation.amount, 15000);
      expect(violation.action, contains('不足15,000円'));
      expect(violation.action, contains('既存残高130,000円の一括返済は求めません'));
      expect(violation.problem, contains('返済日25日'));
    });

    test('flags even a one-yen repayment shortfall', () {
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 500000,
          'ファミペイ': -130000,
        },
        baseDate: baseDate,
        revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
          'famipay_card': AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 5000,
            newUsageAmount: 30000,
          ),
        },
        actualPaymentAmounts: const <String, double>{'famipay_card': 34999},
        paidAccountNames: const <String>{'famipay_card'},
      );

      final report = monitor.evaluate(workbook: workbook);

      expect(report.revolvingCardViolations.single.amount, 1);
    });

    test('revolving violation includes imported usage items and import status',
        () {
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 500000,
          'ファミペイ': -150000,
        },
        baseDate: baseDate,
        revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
          'famipay_card': AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 5000,
          ),
        },
        cardStatementLines: const <AssetLiabilityCardStatementLine>[
          AssetLiabilityCardStatementLine(
            id: 'line_1',
            billingAccountId: 'famipay_card',
            billingAccountName: 'ファミペイ',
            postedAt: null,
            description: '買い物A',
            amount: 20000,
          ),
        ],
        actualPaymentAmounts: const <String, double>{'famipay_card': 10000},
        paidAccountNames: const <String>{'famipay_card'},
      );

      final report = monitor.evaluate(workbook: workbook);
      expect(report.revolvingCardViolations, hasLength(1));
      final violation = report.revolvingCardViolations.single;
      expect(violation.hasImportedStatement, isTrue);
      expect(violation.usageItems, hasLength(1));
      expect(
        report.revolvingBillingsByAccountId.containsKey('famipay_card'),
        isTrue,
      );
    });
  });

  group('AssetDebtDisciplineMonitor — 統合', () {
    test('card usage covered on the 25th does not violate either pledge', () {
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{
          'bank': 500000,
          'ファミペイ': -300000,
        },
        baseDate: baseDate,
        revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
          'famipay_card': AssetLiabilityRevolvingCreditConfig(
            monthlyAmount: 3000,
            newUsageAmount: 100000,
          ),
        },
      );
      final id = debtId(workbook, 'ファミペイ');

      final report = monitor.evaluate(
        workbook: workbook,
        priorBalancesByAccountId: <String, double>{id: 200000},
      );

      expect(report.zeroNewBorrowingAchieved, isTrue);
      expect(report.newUsageRepaymentAchieved, isTrue);
      expect(report.isCompliant, isTrue);
      expect(report.newBorrowingViolations, isEmpty);
      expect(report.revolvingCardViolations, isEmpty);
      expect(report.totalCarriedOver, greaterThan(190000));
    });

    test('excludes full-payment fixed costs (rent/utility)', () {
      final workbook = planner.buildWorkbook(
        latestSnapshot: const <String, double>{'bank': 500000, '家賃': -80000},
        baseDate: baseDate,
      );
      final id = debtId(workbook, '家賃');

      final report = monitor.evaluate(
        workbook: workbook,
        priorBalancesByAccountId: <String, double>{id: 0},
      );

      expect(report.isCompliant, isTrue);
    });

    test('exposes kind classification helpers', () {
      expect(
        AssetDebtDisciplineMonitor.isLumpSumCardKind(
          AssetLiabilityAccountKind.creditCard,
        ),
        isTrue,
      );
      expect(
        AssetDebtDisciplineMonitor.isLumpSumCardKind(
          AssetLiabilityAccountKind.cardLoan,
        ),
        isFalse,
      );
      expect(
        AssetDebtDisciplineMonitor.isBorrowingKind(
          AssetLiabilityAccountKind.utility,
        ),
        isFalse,
      );
    });

    test(
      'enforcing one-shot card policy reduces revolving card violation count (#4902)',
      () {
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'ファミペイ': -150000,
          },
          baseDate: baseDate,
          revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
            'famipay_card': AssetLiabilityRevolvingCreditConfig(
              monthlyAmount: 5000,
              newUsageAmount: 20000,
            ),
          },
          actualPaymentAmounts: const <String, double>{'famipay_card': 10000},
          paidAccountNames: const <String>{'famipay_card'},
        );

        final initialReport = monitor.evaluate(workbook: workbook);
        expect(initialReport.revolvingCardViolations, hasLength(1));
        expect(initialReport.unresolvedViolationCount, equals(1));
        final initialViolation = initialReport.revolvingCardViolations.single;
        expect(initialViolation.payoffIn24MonthsPayment, isNotNull);
        expect(initialViolation.payoffIn24MonthsPayment! > 0, isTrue);
        expect(initialViolation.oneShotChangeCompleted, isFalse);

        final reducedReport = monitor.evaluate(
          workbook: workbook,
          cardUsagePolicies: const <String, AssetCardUsagePolicy>{
            'famipay_card': AssetCardUsagePolicy(enforceOneShot: true),
          },
        );
        expect(reducedReport.revolvingCardViolations, hasLength(1));
        expect(
          reducedReport.revolvingCardViolations.single.oneShotChangeCompleted,
          isTrue,
        );
        expect(reducedReport.unresolvedViolationCount, equals(0));
        expect(reducedReport.unresolvedViolations, isEmpty);
      },
    );

    test(
      'revolving violation includes balanceDelta and 24-month payoff line (#4902)',
      () {
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'ファミペイ': -207446,
          },
          baseDate: baseDate,
          revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
            'famipay_card': AssetLiabilityRevolvingCreditConfig(
              monthlyAmount: 5000,
              newUsageAmount: 107446,
            ),
          },
          actualPaymentAmounts: const <String, double>{'famipay_card': 10000},
          paidAccountNames: const <String>{'famipay_card'},
        );

        final report = monitor.evaluate(
          workbook: workbook,
          priorBalancesByAccountId: const <String, double>{
            'famipay_card': 100000,
          },
        );
        expect(report.revolvingCardViolations, hasLength(1));
        final violation = report.revolvingCardViolations.single;
        expect(violation.balanceDelta, closeTo(107446, 1.0));
        expect(violation.payoffIn24MonthsPayment, isNotNull);
      },
    );
  });

  group('AssetDebtDisciplineMonitor — 残高未更新分離・照合済み・引落日固定', () {
    test(
      'moves paid loan with stale prior-month balance and zero delta to staleBalanceNotices',
      () {
        // 11/28 の残高のまま 12 月に入り返済済みチェックだけを付けたケース
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'じぶんローン': -200000,
          },
          baseDate: DateTime(2026, 12, 6),
          paymentDayOverrides: const <String, int>{'jibun_bank_card_loan': 5},
          monthlyPaymentOverrides: const <String, double>{
            'jibun_bank_card_loan': 15000,
          },
          paidAccountNames: const <String>{'jibun_bank_card_loan'},
          actualPaymentAmounts: const <String, double>{
            'jibun_bank_card_loan': 15000,
          },
        );
        final id = debtId(workbook, 'じぶんローン');

        final report = monitor.evaluate(
          workbook: workbook,
          priorBalancesByAccountId: <String, double>{id: 200000},
          balanceUpdatedAtByAccountId: <String, DateTime>{
            id: DateTime(2026, 11, 28),
          },
        );

        expect(report.newBorrowingViolations, isEmpty);
        expect(report.zeroNewBorrowingAchieved, isTrue);
        expect(report.totalNewBorrowing, 0.0);
        expect(report.staleBalanceNotices, hasLength(1));
        final notice = report.staleBalanceNotices.single;
        expect(notice.accountId, id);
        expect(notice.expectedBalanceAfterPayment, lessThan(200000));
        expect(notice.message, contains('11/28'));
      },
    );

    test(
      'still flags paid loan with zero delta when balance was updated on/after payment day this month',
      () {
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'モビット': -200000,
          },
          baseDate: DateTime(2026, 12, 20),
          monthlyPaymentOverrides: const <String, double>{'mobit': 50000},
          paymentDayOverrides: const <String, int>{'mobit': 15},
          paidAccountNames: const <String>{'mobit'},
          actualPaymentAmounts: const <String, double>{'mobit': 50000},
        );
        final id = debtId(workbook, 'モビット');

        final report = monitor.evaluate(
          workbook: workbook,
          priorBalancesByAccountId: <String, double>{id: 200000},
          balanceUpdatedAtByAccountId: <String, DateTime>{
            id: DateTime(2026, 12, 18),
          },
        );

        expect(report.staleBalanceNotices, isEmpty);
        expect(report.newBorrowingViolations, hasLength(1));
      },
    );

    test(
      'excludes reconciled account from newBorrowingViolations for the month',
      () {
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'モビット': -200000,
          },
          baseDate: DateTime(2026, 12, 20),
          monthlyPaymentOverrides: const <String, double>{'mobit': 50000},
          paidAccountNames: const <String>{'mobit'},
          actualPaymentAmounts: const <String, double>{'mobit': 50000},
        );
        final id = debtId(workbook, 'モビット');

        final report = monitor.evaluate(
          workbook: workbook,
          priorBalancesByAccountId: <String, double>{id: 200000},
          reconciledNewBorrowingAccountIds: <String>{id},
        );

        expect(report.newBorrowingViolations, isEmpty);
        expect(report.totalNewBorrowing, 0.0);
        expect(report.zeroNewBorrowingAchieved, isTrue);
      },
    );

    test(
      'does NOT flag non-25th card when newUsage is zero and minimum payment is covered',
      () {
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'auPayカード': -100000,
          },
          baseDate: baseDate,
          paymentDayOverrides: const <String, int>{'aupay_card': 10},
          confirmedPaymentDays: const <String, double>{'aupay_card': 10},
          revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
            'aupay_card': AssetLiabilityRevolvingCreditConfig(
              monthlyAmount: 5000,
              newUsageAmount: 0,
            ),
          },
          monthlyPaymentOverrides: const <String, double>{'aupay_card': 5000},
        );

        final report = monitor.evaluate(workbook: workbook);
        expect(report.revolvingCardViolations, isEmpty);
        expect(report.newUsageRepaymentAchieved, isTrue);
      },
    );

    test(
      'fixedPaymentDayUnchangeable suppresses payday-only violation while still catching shortfall',
      () {
        final workbookCovered = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'auPayカード': -120000,
          },
          baseDate: baseDate,
          paymentDayOverrides: const <String, int>{'aupay_card': 10},
          confirmedPaymentDays: const <String, double>{'aupay_card': 10},
          revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
            'aupay_card': AssetLiabilityRevolvingCreditConfig(
              monthlyAmount: 5000,
              newUsageAmount: 20000,
            ),
          },
          actualPaymentAmounts: const <String, double>{'aupay_card': 25000},
          paidAccountNames: const <String>{'aupay_card'},
        );

        final unfixedReport = monitor.evaluate(workbook: workbookCovered);
        expect(unfixedReport.revolvingCardViolations, hasLength(1));
        final unfixedViolation = unfixedReport.revolvingCardViolations.single;
        expect(unfixedViolation.paydayMismatch, isTrue);
        expect(unfixedViolation.amount, 0);

        final fixedReport = monitor.evaluate(
          workbook: workbookCovered,
          cardUsagePolicies: const <String, AssetCardUsagePolicy>{
            'aupay_card': AssetCardUsagePolicy(
              enforceOneShot: false,
              fixedPaymentDayUnchangeable: true,
            ),
          },
        );
        expect(fixedReport.revolvingCardViolations, isEmpty);

        // 引落日固定でも返済額自体が不足していれば引き続き検知する
        final workbookShortfall = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'auPayカード': -120000,
          },
          baseDate: baseDate,
          paymentDayOverrides: const <String, int>{'aupay_card': 10},
          confirmedPaymentDays: const <String, double>{'aupay_card': 10},
          revolvingConfigs: const <String, AssetLiabilityRevolvingCreditConfig>{
            'aupay_card': AssetLiabilityRevolvingCreditConfig(
              monthlyAmount: 5000,
              newUsageAmount: 20000,
            ),
          },
          actualPaymentAmounts: const <String, double>{'aupay_card': 10000},
          paidAccountNames: const <String>{'aupay_card'},
        );

        final shortfallReport = monitor.evaluate(
          workbook: workbookShortfall,
          cardUsagePolicies: const <String, AssetCardUsagePolicy>{
            'aupay_card': AssetCardUsagePolicy(
              enforceOneShot: false,
              fixedPaymentDayUnchangeable: true,
            ),
          },
        );
        expect(shortfallReport.revolvingCardViolations, hasLength(1));
        expect(shortfallReport.revolvingCardViolations.single.amount, 15000);
        expect(
          shortfallReport.revolvingCardViolations.single.paydayMismatch,
          isFalse,
        );
        expect(
          shortfallReport.revolvingCardViolations.single.problem,
          contains('10日・固定'),
        );
      },
    );

    test(
      'does NOT double-count prior-month cycle payment when same balance is re-recorded today (Acom 12/28 case)',
      () {
        final workbookSameBalance = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'アコムカードローン': -708794,
          },
          baseDate: DateTime(2026, 12, 6),
          salaryDay: 25,
          paymentDayOverrides: const <String, int>{'acom_card_loan': 28},
          monthlyPaymentOverrides: const <String, double>{
            'acom_card_loan': 22000,
          },
          paidAccountNames: const <String>{'acom_card_loan'},
          actualPaymentAmounts: const <String, double>{
            'acom_card_loan': 22000,
          },
        );
        final id = debtId(workbookSameBalance, 'アコムカードローン');

        final cleanReport = monitor.evaluate(
          workbook: workbookSameBalance,
          priorBalancesByAccountId: <String, double>{id: 708794},
          balanceUpdatedAtByAccountId: <String, DateTime>{
            id: DateTime(2026, 12, 6),
          },
        );
        expect(cleanReport.newBorrowingViolations, isEmpty);
        expect(cleanReport.staleBalanceNotices, isEmpty);
        expect(cleanReport.zeroNewBorrowingAchieved, isTrue);

        // 実際に今月残高が増えた場合は引き続き追加借入として検知する
        final workbookIncreased = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'アコムカードローン': -758794,
          },
          baseDate: DateTime(2026, 12, 6),
          salaryDay: 25,
          paymentDayOverrides: const <String, int>{'acom_card_loan': 28},
          monthlyPaymentOverrides: const <String, double>{
            'acom_card_loan': 22000,
          },
          paidAccountNames: const <String>{'acom_card_loan'},
          actualPaymentAmounts: const <String, double>{
            'acom_card_loan': 22000,
          },
        );
        final increasedReport = monitor.evaluate(
          workbook: workbookIncreased,
          priorBalancesByAccountId: <String, double>{id: 708794},
          balanceUpdatedAtByAccountId: <String, DateTime>{
            id: DateTime(2026, 12, 6),
          },
        );
        expect(increasedReport.newBorrowingViolations, hasLength(1));
        expect(increasedReport.totalNewBorrowing, greaterThan(40000));
      },
    );

    test(
      'does NOT double-count paid loan when paidStateFromPriorCycle is true',
      () {
        final workbook = planner.buildWorkbook(
          latestSnapshot: const <String, double>{
            'bank': 500000,
            'モビット': -200000,
          },
          baseDate: DateTime(2026, 12, 26),
          salaryDay: 25,
          paymentDayOverrides: const <String, int>{'mobit': 26},
          monthlyPaymentOverrides: const <String, double>{'mobit': 40000},
          paidAccountNames: const <String>{'mobit'},
          actualPaymentAmounts: const <String, double>{'mobit': 40000},
        );
        final id = debtId(workbook, 'モビット');

        final unguardedReport = monitor.evaluate(
          workbook: workbook,
          priorBalancesByAccountId: <String, double>{id: 200000},
          paidStateFromPriorCycle: false,
        );
        expect(unguardedReport.newBorrowingViolations, hasLength(1));

        final guardedReport = monitor.evaluate(
          workbook: workbook,
          priorBalancesByAccountId: <String, double>{id: 200000},
          paidStateFromPriorCycle: true,
        );
        expect(guardedReport.newBorrowingViolations, isEmpty);
        expect(guardedReport.zeroNewBorrowingAchieved, isTrue);
      },
    );
  });
}
