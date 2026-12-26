import 'package:flutter/material.dart';

import '../services/asset_monthly_cashflow_review_service.dart';
import '../services/asset_monthly_report_service.dart';
import '../services/asset_surplus_investment_store.dart';
import '../utils/web_text_downloader.dart';

/// 月次収支報告書の出力カード (2026-12-26 ユーザー指示)。
///
/// 月を選んで、収入・支出・黒字額・カテゴリ別内訳・純資産・余剰残金・
/// 支払予定・外食禁止進捗・黒字額の株式投資記録を CSV と
/// 印刷/PDF保存用 HTML でダウンロードできる。推定月は推定と明記する。
class AssetMonthlyReportCard extends StatefulWidget {
  final AssetMonthlyCashflowReview review;
  final String? ownerId;
  final double? surplusCash;
  final double? cashLikeTotal;
  final String Function(double) currencyFormatter;

  const AssetMonthlyReportCard({
    super.key,
    required this.review,
    required this.currencyFormatter,
    this.ownerId,
    this.surplusCash,
    this.cashLikeTotal,
  });

  @override
  State<AssetMonthlyReportCard> createState() => _AssetMonthlyReportCardState();
}

class _AssetMonthlyReportCardState extends State<AssetMonthlyReportCard> {
  String? _selectedMonthKey;
  Map<String, AssetSurplusInvestmentRecord> _investmentRecords = const {};

  @override
  void initState() {
    super.initState();
    _loadInvestmentRecords();
  }

  Future<void> _loadInvestmentRecords() async {
    final owner = widget.ownerId;
    if (owner == null || owner.isEmpty) return;
    try {
      final records = await AssetSurplusInvestmentStore.forOwner(owner).load();
      if (!mounted) return;
      setState(() => _investmentRecords = records);
    } catch (_) {
      // 記録が読めなくても報告書自体は出せる (記録なしとして扱う)。
    }
  }

  String get _monthKey {
    final selected = _selectedMonthKey;
    if (selected != null) return selected;
    final current = widget.review.currentMonth;
    if (current != null) return current.monthKey;
    final latest = widget.review.latestRecorded;
    if (latest != null) return latest.monthKey;
    return widget.review.months.last.monthKey;
  }

  AssetMonthlyReport get _report => const AssetMonthlyReportService().build(
        review: widget.review,
        monthKey: _monthKey,
        surplusCash: widget.surplusCash,
        cashLikeTotal: widget.cashLikeTotal,
        investmentRecords: _investmentRecords,
      );

  String _yen(double? value) =>
      value == null ? '—' : widget.currencyFormatter(value);

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final theme = Theme.of(context);
    return Card(
      key: const Key('asset_monthly_report_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.description_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '月次収支報告書',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '月を選んで、収入・支出・黒字額・カテゴリ別内訳・純資産・'
              '余剰残金・支払予定・外食禁止進捗・黒字額の株式投資記録を'
              '出力できます。推定月は推定と明記します。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            DropdownButton<String>(
              key: const Key('asset_monthly_report_month_dropdown'),
              value: _monthKey,
              isExpanded: true,
              items: [
                for (final month in widget.review.months)
                  DropdownMenuItem(
                    value: month.monthKey,
                    child: Text(
                      '${month.monthKey}'
                      '${month.hasEstimate ? '（推定）' : ''}'
                      '${month.isCurrentMonth ? '（当月）' : ''}',
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() => _selectedMonthKey = value);
              },
            ),
            const SizedBox(height: 8),
            Text(
              key: const Key('asset_monthly_report_summary'),
              '${report.monthKey}${report.isEstimate ? '（推定）' : ''} '
              '収入 ${_yen(report.income)} / 支出 ${_yen(report.expense)} / '
              '黒字額 ${_yen(report.cashflow)} / 純資産 ${_yen(report.netWorth)} / '
              '余剰残金 ${_yen(report.surplusCash)}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('asset_monthly_report_csv_button'),
                  onPressed: () {
                    downloadTextFile(
                      const AssetMonthlyReportService().toCsv(report),
                      report.csvFileName,
                      mimeType: 'text/csv;charset=utf-8',
                    );
                  },
                  icon: const Icon(Icons.table_chart_outlined),
                  label: const Text('CSVダウンロード'),
                ),
                OutlinedButton.icon(
                  key: const Key('asset_monthly_report_html_button'),
                  onPressed: () {
                    downloadTextFile(
                      const AssetMonthlyReportService()
                          .toPrintableHtml(report),
                      report.htmlFileName,
                      mimeType: 'text/html;charset=utf-8',
                    );
                  },
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('印刷・PDF用HTML'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
