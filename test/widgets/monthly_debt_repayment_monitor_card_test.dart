import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/monthly_debt_repayment_monitor_service.dart';
import 'package:my_web_app/widgets/monthly_debt_repayment_monitor_card.dart';

void main() {
  testWidgets(
    'renders monthly debt repayment monitor figures and refresh button',
    (tester) async {
      var pressed = false;
      const summary = MonthlyDebtRepaymentMonitorSummary(
        totalDebtCount: 12,
        paidDebtCount: 9,
        scheduledPaymentTotal: 304942,
        actualPaidTotal: 240502,
        unpaidPaymentTotal: 82713,
        overduePaymentCount: 2,
        totalDebtBalance: 7762213,
        monthOverMonthDebtDelta: 103335,
        noNewDebtStreakDays: 23,
        status: MonthlyDebtMonitorStatus.overdueAlert,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MonthlyDebtRepaymentMonitorCard(
                summary: summary,
                onSaveSnapshot: () => pressed = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('今月の借金返済モニター'), findsOneWidget);
      expect(find.text('期限超過あり'), findsOneWidget);
      expect(find.text('返済進捗 9/12件 (75%)'), findsOneWidget);
      expect(find.text('¥240,502'), findsOneWidget);
      expect(find.text('¥304,942'), findsOneWidget);
      expect(find.text('¥82,713'), findsOneWidget);
      expect(find.text('2件'), findsOneWidget);
      expect(find.text('¥7,762,213 (+¥103,335)'), findsOneWidget);
      expect(find.text('23日'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('monthly_debt_monitor_save_snapshot_button')),
      );
      expect(pressed, isTrue);
    },
  );
}
