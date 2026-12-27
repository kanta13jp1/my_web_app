import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_side_business_monthly_report_service.dart';
import 'package:my_web_app/services/salary_spending_breakdown_service.dart';

void main() {
  SalarySpendingEntry expense(int month, double amount, String description) =>
      SalarySpendingEntry(
        date: DateTime(2026, month, 10),
        amount: amount,
        description: description,
        sourceLabel: 'test',
      );

  SalaryIncomeEntry income(int month, double amount, String description) =>
      SalaryIncomeEntry(
        date: DateTime(2026, month, 15),
        amount: amount,
        description: description,
      );

  test('副業アプリ開発と株式投資を月ごとに集計し他は含めない', () {
    final report = const AssetSideBusinessMonthlyReportService().build(
      asOf: DateTime(2026, 12, 27),
      incomes: [
        income(11, 5000, 'KDP 電子書籍 売上'),
        income(12, 1200, '配当金 証券'),
        income(12, 416709, '給与'),
      ],
      expenses: [
        expense(11, 3000, 'Claude 副業アプリ開発'),
        expense(12, 10000, 'プチ株 証券 買付'),
        expense(12, 63000, '家賃'),
      ],
      securitiesTotalByMonth: const {'2026-11': 69227, '2026-12': 75000},
    );

    final november = report.months[10];
    expect(november.appIncome, 5000);
    expect(november.appExpense, 3000);
    expect(november.appNet, 2000);
    expect(november.securitiesDelta, isNull);

    final december = report.months[11];
    expect(december.stockIncome, 1200);
    expect(december.stockExpense, 10000);
    expect(december.stockNet, -8800);
    expect(december.securitiesTotal, 75000);
    expect(december.securitiesDelta, 5773);

    expect(report.appNetYearToDate, 2000);
    expect(report.stockNetYearToDate, -8800);
    expect(report.totalNetYearToDate, -6800);
    expect(report.hasAnyRecord, isTrue);
  });

  test('分類できない収支だけなら記録なし、CSVに2区分と別掲が出る', () {
    final report = const AssetSideBusinessMonthlyReportService().build(
      asOf: DateTime(2026, 12, 27),
      incomes: [income(12, 416709, '給与')],
      expenses: [expense(12, 63000, '家賃')],
    );
    expect(report.hasAnyRecord, isFalse);
    final csv = const AssetSideBusinessMonthlyReportService().toCsv(report);
    expect(csv, contains('副業アプリ開発 収入(円)'));
    expect(csv, contains('株式投資 収支(円)'));
    expect(csv, contains('証券評価額(円・別掲)'));
    expect(csv, contains('年初来合計'));
  });

  test('両区分に当たる説明は株式を優先する', () {
    expect(
      AssetSideBusinessMonthlyReportService.classify('証券アプリ開発'),
      AssetSideBusinessSegment.stockInvestment,
    );
    expect(AssetSideBusinessMonthlyReportService.classify('食費'), isNull);
  });
}
