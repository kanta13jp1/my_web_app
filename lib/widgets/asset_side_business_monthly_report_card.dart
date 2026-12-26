import 'package:flutter/material.dart';

import '../services/asset_side_business_monthly_report_service.dart';
import '../utils/web_text_downloader.dart';

/// 副業月次収支報告カード (2026-12-27 ユーザー定義)。
///
/// 副業 = 副業アプリ開発 + 株式投資。月ごとに収入・支出・収支を
/// 2区分と合計で表示し、証券評価額と前月比は現金収支と混ぜず別掲する。
/// 分類は説明文キーワードによるため、分類できない収支は含まれない。
class AssetSideBusinessMonthlyReportCard extends StatelessWidget {
  final AssetSideBusinessMonthlyReport report;
  final String Function(double) currencyFormatter;

  const AssetSideBusinessMonthlyReportCard({
    super.key,
    required this.report,
    required this.currencyFormatter,
  });

  String _yen(double value) => currencyFormatter(value);

  String _signed(double value) =>
      value > 0 ? '+${_yen(value)}' : _yen(value);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visibleMonths =
        report.months.where((m) => m.hasRecord || m.securitiesTotal != null);
    return Card(
      key: const Key('asset_side_business_monthly_report_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.work_outline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '副業 月次収支報告（${report.year}年）',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '副業は副業アプリ開発と株式投資の2区分です。'
              '既存の収支記録を説明文で分類して月ごとに集計します。'
              '分類できない収支は含まれません。'
              '証券評価額と前月比は現金収支とは別掲です。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Text(
              key: const Key('asset_side_business_ytd_summary'),
              '年初来: アプリ開発 ${_signed(report.appNetYearToDate)}'
              '（収入 ${_yen(report.appIncomeYearToDate)} / '
              '支出 ${_yen(report.appExpenseYearToDate)}）・'
              '株式投資 ${_signed(report.stockNetYearToDate)}'
              '（収入 ${_yen(report.stockIncomeYearToDate)} / '
              '支出 ${_yen(report.stockExpenseYearToDate)}）・'
              '副業合計 ${_signed(report.totalNetYearToDate)}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            if (!report.hasAnyRecord)
              Text(
                '分類できる副業収支の記録がまだありません。'
                '収支の説明に「副業」「KDP」「配当」「証券」等を含めると'
                'ここに集計されます。',
                style: theme.textTheme.bodySmall,
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  key: const Key('asset_side_business_monthly_table'),
                  columns: const [
                    DataColumn(label: Text('月')),
                    DataColumn(label: Text('アプリ開発 収入'), numeric: true),
                    DataColumn(label: Text('アプリ開発 支出'), numeric: true),
                    DataColumn(label: Text('アプリ開発 収支'), numeric: true),
                    DataColumn(label: Text('株式 収入'), numeric: true),
                    DataColumn(label: Text('株式 支出'), numeric: true),
                    DataColumn(label: Text('株式 収支'), numeric: true),
                    DataColumn(label: Text('副業合計 収支'), numeric: true),
                    DataColumn(label: Text('証券評価額（別掲）'), numeric: true),
                    DataColumn(label: Text('評価額 前月比'), numeric: true),
                  ],
                  rows: [
                    for (final month in visibleMonths)
                      DataRow(
                        cells: [
                          DataCell(Text(month.monthKey)),
                          DataCell(Text(_yen(month.appIncome))),
                          DataCell(Text(_yen(month.appExpense))),
                          DataCell(Text(_signed(month.appNet))),
                          DataCell(Text(_yen(month.stockIncome))),
                          DataCell(Text(_yen(month.stockExpense))),
                          DataCell(Text(_signed(month.stockNet))),
                          DataCell(Text(_signed(month.totalNet))),
                          DataCell(
                            Text(
                              month.securitiesTotal == null
                                  ? '—'
                                  : _yen(month.securitiesTotal!),
                            ),
                          ),
                          DataCell(
                            Text(
                              month.securitiesDelta == null
                                  ? '—'
                                  : _signed(month.securitiesDelta!),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('asset_side_business_csv_button'),
              onPressed: () {
                downloadTextFile(
                  const AssetSideBusinessMonthlyReportService().toCsv(report),
                  'side-business-monthly-report-${report.year}.csv',
                  mimeType: 'text/csv;charset=utf-8',
                );
              },
              icon: const Icon(Icons.table_chart_outlined),
              label: const Text('副業月次収支 CSVダウンロード'),
            ),
          ],
        ),
      ),
    );
  }
}
