import 'asset_monthly_cashflow_review_service.dart';
import 'asset_surplus_investment_store.dart';

/// 月次収支報告書 (2026-12-26 ユーザー指示) の純生成サービス。
///
/// 選択した月の収入・支出・黒字額・カテゴリ別内訳・純資産・余剰残金・
/// 支払予定・外食禁止進捗 (連続黒字月数)・黒字額の株式投資記録を、
/// CSV と印刷/PDF保存しやすい HTML の2形式で出力する。
///
/// 推定月は「推定」と明記し、実績と区別する。推定値を実績として
/// 黒字判定・連続黒字・投資記録に混ぜない (見直しサービスの前提を維持)。
/// 余剰残金は呼び出し側が既存定義 (手元資金 − 未払い支払予定) で
/// 算出した現在値をそのまま受け取り、ここでは再定義しない。
class AssetMonthlyReport {
  final String monthKey;

  /// 推定補完された項目が1つでもあるか。
  final bool isEstimate;

  /// 項目別の推定フラグ (収入実額+支出推定のような混在月を分けて示す)。
  final bool incomeIsEstimate;
  final bool expenseIsEstimate;
  final bool cashflowIsEstimate;
  final bool netWorthIsEstimate;
  final bool hasRecord;
  final double? income;
  final double? expense;
  final double? cashflow;
  final double? netWorth;
  final double? scheduledPayment;
  final double? paidPayment;
  final double? unpaidPayment;
  final double? surplusCash;
  final double? cashLikeTotal;
  final int consecutiveSurplusMonths;
  final bool eatingOutUnlocked;
  final double surplusToInvestmentYearToDate;
  final AssetSurplusInvestmentRecord? investmentRecord;
  final List<({String category, double amount})> categoryExpenses;
  final DateTime generatedAt;

  const AssetMonthlyReport({
    required this.monthKey,
    required this.isEstimate,
    this.incomeIsEstimate = false,
    this.expenseIsEstimate = false,
    this.cashflowIsEstimate = false,
    this.netWorthIsEstimate = false,
    required this.hasRecord,
    required this.income,
    required this.expense,
    required this.cashflow,
    required this.netWorth,
    required this.scheduledPayment,
    required this.paidPayment,
    required this.unpaidPayment,
    required this.surplusCash,
    required this.cashLikeTotal,
    required this.consecutiveSurplusMonths,
    required this.eatingOutUnlocked,
    required this.surplusToInvestmentYearToDate,
    required this.investmentRecord,
    required this.categoryExpenses,
    required this.generatedAt,
  });

  String get title => '月次収支報告書 $monthKey${isEstimate ? '（推定）' : ''}';

  String get csvFileName => 'monthly-report-$monthKey.csv';
  String get htmlFileName => 'monthly-report-$monthKey.html';
}

class AssetMonthlyReportService {
  const AssetMonthlyReportService();

  AssetMonthlyReport build({
    required AssetMonthlyCashflowReview review,
    required String monthKey,
    double? surplusCash,
    double? cashLikeTotal,
    Map<String, AssetSurplusInvestmentRecord> investmentRecords = const {},
    DateTime? generatedAt,
  }) {
    AssetMonthlyReviewMonth? month;
    for (final candidate in review.months) {
      if (candidate.monthKey == monthKey) month = candidate;
    }
    final isEstimate = month?.hasEstimate ?? false;
    return AssetMonthlyReport(
      monthKey: monthKey,
      isEstimate: isEstimate,
      // 項目ごとに実額を優先し、不足項目だけ推定値を使う。収入実額が
      // ある月を推定収入で上書きしない。
      incomeIsEstimate: month != null &&
          month.income == null &&
          month.estimatedIncome != null,
      expenseIsEstimate: month != null &&
          month.expense == null &&
          month.estimatedExpense != null,
      cashflowIsEstimate: month != null &&
          month.cashflow == null &&
          month.estimatedCashflow != null,
      netWorthIsEstimate: month != null &&
          month.netWorth == null &&
          month.estimatedNetWorth != null,
      hasRecord: month?.hasRecord ?? false,
      income: month?.income ?? month?.estimatedIncome,
      expense: month?.expense ?? month?.estimatedExpense,
      cashflow: month?.cashflow ?? month?.estimatedCashflow,
      netWorth: month?.displayNetWorth,
      scheduledPayment: month?.scheduledPayment,
      paidPayment: month?.paidPayment,
      unpaidPayment: month?.unpaidPayment,
      surplusCash: surplusCash,
      cashLikeTotal: cashLikeTotal,
      consecutiveSurplusMonths: review.consecutiveSurplusMonths,
      eatingOutUnlocked: review.eatingOutUnlocked,
      surplusToInvestmentYearToDate: review.surplusToInvestmentYearToDate,
      investmentRecord: investmentRecords[monthKey],
      categoryExpenses: review.categoryExpenses,
      generatedAt: generatedAt ?? DateTime.now(),
    );
  }

  /// Excel で開けるよう BOM 付き UTF-8 CSV。金額は数値のまま出す。
  String toCsv(AssetMonthlyReport report) {
    final rows = <List<String>>[
      ['月次収支報告書', report.monthKey, report.isEstimate ? '推定' : '実績'],
      ['生成日時', report.generatedAt.toIso8601String(), ''],
      ['項目', '金額(円)', '備考'],
      ['収入', _num(report.income), report.incomeIsEstimate ? '推定' : ''],
      ['支出', _num(report.expense), report.expenseIsEstimate ? '推定' : ''],
      [
        '返済後残り(収入-支払済返済等)',
        _num(report.cashflow),
        report.cashflowIsEstimate ? '推定' : '',
      ],
      ['純資産', _num(report.netWorth), report.netWorthIsEstimate ? '推定' : ''],
      ['余剰残金（現在・支払予定を全て引いた後）', _num(report.surplusCash), ''],
      ['手元資金（現金・全預金・現在）', _num(report.cashLikeTotal), ''],
      ['支払予定合計', _num(report.scheduledPayment), ''],
      ['支払済', _num(report.paidPayment), ''],
      ['未払い', _num(report.unpaidPayment), ''],
      [
        '外食禁止進捗（連続黒字月数・完了月の純資産増減が0円以上で黒字）',
        '${report.consecutiveSurplusMonths}',
        report.eatingOutUnlocked ? '3か月達成・解禁' : '3か月連続まで外食禁止',
      ],
      [
        '年初来 純資産増加合計(株式投資へ回す原資の目安)',
        _num(report.surplusToInvestmentYearToDate),
        '',
      ],
      [
        '当月 純資産増加分の株式投資記録',
        _num(report.investmentRecord?.amount),
        report.investmentRecord == null
            ? '記録なし'
            : '記録日時 ${report.investmentRecord!.recordedAt.toIso8601String()}',
      ],
      ['カテゴリ別支出（当給料サイクル）', '', ''],
      for (final entry in report.categoryExpenses)
        [entry.category, _num(entry.amount), ''],
    ];
    return '\uFEFF${rows.map((r) => r.map(_csvCell).join(',')).join('\r\n')}\r\n';
  }

  /// 印刷して PDF 保存しやすい単体 HTML。外部リソースなし。
  String toPrintableHtml(AssetMonthlyReport report) {
    String yen(double? value) {
      if (value == null) return '—';
      final rounded = value.round();
      final sign = rounded < 0 ? '-' : '';
      final digits = rounded.abs().toString();
      final buffer = StringBuffer();
      for (var i = 0; i < digits.length; i++) {
        if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
        buffer.write(digits[i]);
      }
      return '$sign¥$buffer';
    }

    final estimateNote = report.isEstimate
        ? '<p class="warn">この月は不足項目を他月の実績からの推定値で補っています。推定と明記した項目は実績ではありません。実額項目はそのまま実績です。</p>'
        : '';
    final categories = report.categoryExpenses.isEmpty
        ? '<tr><td colspan="2">表示なし</td></tr>'
        : report.categoryExpenses
            .map(
              (e) =>
                  '<tr><td>${_escape(e.category)}</td><td class="num">${yen(e.amount)}</td></tr>',
            )
            .join();
    return '''<!DOCTYPE html>
<html lang="ja"><head><meta charset="utf-8">
<title>${_escape(report.title)}</title>
<style>
body{font-family:sans-serif;margin:32px;color:#111}
h1{font-size:20px} table{border-collapse:collapse;width:100%;margin:16px 0}
th,td{border:1px solid #999;padding:8px;text-align:left}
.num{text-align:right} .warn{color:#b45309;font-weight:bold}
@media print{body{margin:12mm}}
</style></head><body>
<h1>${_escape(report.title)}</h1>
<p>生成日時: ${report.generatedAt.toIso8601String()}</p>
$estimateNote
<table>
<tr><th>項目</th><th>金額</th></tr>
<tr><td>収入${report.incomeIsEstimate ? '（推定）' : ''}</td><td class="num">${yen(report.income)}</td></tr>
<tr><td>支出${report.expenseIsEstimate ? '（推定）' : ''}</td><td class="num">${yen(report.expense)}</td></tr>
<tr><td>返済後残り(収入-支払済返済等)${report.cashflowIsEstimate ? '（推定）' : ''}</td><td class="num">${yen(report.cashflow)}</td></tr>
<tr><td>純資産${report.netWorthIsEstimate ? '（推定）' : ''}</td><td class="num">${yen(report.netWorth)}</td></tr>
<tr><td>余剰残金（現在・支払予定を全て引いた後）</td><td class="num">${yen(report.surplusCash)}</td></tr>
<tr><td>手元資金（現金・全預金・現在）</td><td class="num">${yen(report.cashLikeTotal)}</td></tr>
<tr><td>支払予定合計</td><td class="num">${yen(report.scheduledPayment)}</td></tr>
<tr><td>支払済</td><td class="num">${yen(report.paidPayment)}</td></tr>
<tr><td>未払い</td><td class="num">${yen(report.unpaidPayment)}</td></tr>
<tr><td>外食禁止進捗（連続黒字月数・完了月の純資産増減が0円以上で黒字）</td><td class="num">${report.consecutiveSurplusMonths} / 3か月${report.eatingOutUnlocked ? '（解禁）' : '（外食禁止中）'}</td></tr>
<tr><td>年初来 純資産増加合計(株式投資へ回す原資の目安)</td><td class="num">${yen(report.surplusToInvestmentYearToDate)}</td></tr>
<tr><td>当月 純資産増加分の株式投資記録</td><td class="num">${report.investmentRecord == null ? '記録なし' : yen(report.investmentRecord!.amount)}</td></tr>
</table>
<h2>カテゴリ別支出（当給料サイクル）</h2>
<table><tr><th>カテゴリ</th><th>金額</th></tr>$categories</table>
</body></html>''';
  }

  static String _num(double? value) =>
      value == null ? '' : value.round().toString();

  static String _csvCell(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
