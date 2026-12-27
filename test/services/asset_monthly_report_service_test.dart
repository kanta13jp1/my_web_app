import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/asset_liability_workbook.dart';
import 'package:my_web_app/services/asset_monthly_cashflow_review_service.dart';
import 'package:my_web_app/services/asset_monthly_report_service.dart';
import 'package:my_web_app/services/asset_surplus_investment_store.dart';

AssetLiabilityMonthlySnapshot _snapshot(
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
    positiveAssetTotal: 0,
    liabilityTotal: 0,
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
  final review = const AssetMonthlyCashflowReviewService().build(
    snapshots: [
      _snapshot('2026-10', netWorth: -6986534, income: 400000, paid: 350000),
      _snapshot('2026-11', netWorth: -7407508, income: 400000, paid: 380000),
    ],
    currentMonthSnapshot: _snapshot(
      '2026-12',
      netWorth: -7209703,
      income: 416709,
      paid: 100000,
      scheduled: 366409,
      unpaid: 266409,
    ),
    asOf: DateTime(2026, 12, 26),
    categoryExpenses: const {'食費': 30000, '家賃': 63000},
  );

  test('実績月の報告書に収入・支出・黒字・純資産・余剰・支払予定が入る', () {
    final report = const AssetMonthlyReportService().build(
      review: review,
      monthKey: '2026-11',
      surplusCash: 120115,
      cashLikeTotal: 386524,
      investmentRecords: {
        '2026-11': AssetSurplusInvestmentRecord(
          monthKey: '2026-11',
          amount: 20000,
          recordedAt: DateTime(2026, 12, 1),
        ),
      },
      generatedAt: DateTime(2026, 12, 26, 20, 30),
    );
    expect(report.isEstimate, isFalse);
    expect(report.income, 400000);
    expect(report.expense, 380000);
    expect(report.cashflow, 20000);
    expect(report.netWorth, -7407508);

    final csv = const AssetMonthlyReportService().toCsv(report);
    expect(csv.startsWith('\uFEFF'), isTrue);
    expect(csv, contains('月次収支報告書,2026-11,実績'));
    expect(csv, contains('返済後残り(収入-支払済返済等),20000'));
    expect(csv, contains('余剰残金（現在・支払予定を全て引いた後）,120115'));
    expect(csv, contains('外食禁止進捗（連続黒字月数・完了月の純資産増減が0円以上で黒字）'));
    expect(csv, contains('当月 純資産増加分の株式投資記録,20000'));
    expect(csv, contains('家賃,63000'));

    final html = const AssetMonthlyReportService().toPrintableHtml(report);
    expect(html, contains('月次収支報告書 2026-11'));
    expect(html, contains('¥20,000'));
    expect(html, isNot(contains('推定値です')));
  });

  test('記録なし月は推定と明記し実績と区別する', () {
    final report = const AssetMonthlyReportService().build(
      review: review,
      monthKey: '2026-01',
      generatedAt: DateTime(2026, 12, 26),
    );
    expect(report.isEstimate, isTrue);
    expect(report.hasRecord, isFalse);
    final csv = const AssetMonthlyReportService().toCsv(report);
    expect(csv, contains('月次収支報告書,2026-01,推定'));
    final html = const AssetMonthlyReportService().toPrintableHtml(report);
    expect(html, contains('（推定）'));
    expect(html, contains('実績ではありません'));
  });
}
