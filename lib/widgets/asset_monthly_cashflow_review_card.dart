import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/asset_monthly_cashflow_review_service.dart';
import '../services/asset_surplus_investment_store.dart';

/// 月次キャッシュフロー見直しカード (2026-12-26 ユーザー決定の反映)。
///
/// 純資産目標と実績の2線グラフ、黒字3か月連続まで外食禁止の進捗、
/// 黒字額を株式投資へ回す方針と記録、カテゴリ別支出、長期スパン表を表示。
class AssetMonthlyCashflowReviewCard extends StatefulWidget {
  const AssetMonthlyCashflowReviewCard({
    super.key,
    required this.review,
    this.ownerId,
    this.currencyFormatter,
  });

  final AssetMonthlyCashflowReview review;
  final String? ownerId;
  final String Function(double value)? currencyFormatter;

  @override
  State<AssetMonthlyCashflowReviewCard> createState() =>
      _AssetMonthlyCashflowReviewCardState();
}

class _AssetMonthlyCashflowReviewCardState
    extends State<AssetMonthlyCashflowReviewCard> {
  static const Color _accent = Color(0xFF2563EB);
  static const Color _goal = Color(0xFF0D9488);
  static const Color _danger = Color(0xFFDC2626);
  static const Color _safe = Color(0xFF059669);
  static const Color _muted = Color(0xFF6B7280);

  Map<String, AssetSurplusInvestmentRecord> _records = {};
  bool _saving = false;

  AssetMonthlyCashflowReview get review => widget.review;

  String _yen(double value) =>
      widget.currencyFormatter?.call(value) ?? '¥${value.round()}';

  String _signedYen(double value) =>
      '${value >= 0 ? '+' : '-'}${_yen(value.abs())}';

  @override
  void initState() {
    super.initState();
    _loadRecords();
  }

  Future<void> _loadRecords() async {
    final owner = widget.ownerId;
    if (owner == null || owner.isEmpty) return;
    try {
      final records = await AssetSurplusInvestmentStore.forOwner(owner).load();
      if (mounted) setState(() => _records = records);
    } catch (_) {
      // 記録が読めなくても表示は続ける。
    }
  }

  Future<void> _recordInvestment(AssetMonthlyReviewMonth month) async {
    final owner = widget.ownerId;
    final amount = month.cashflow;
    if (owner == null || owner.isEmpty || amount == null || _saving) return;
    setState(() => _saving = true);
    try {
      final record = AssetSurplusInvestmentRecord(
        monthKey: month.monthKey,
        amount: amount,
        recordedAt: DateTime.now(),
      );
      await AssetSurplusInvestmentStore.forOwner(owner).saveRecord(record);
      if (mounted) {
        setState(() => _records = {..._records, month.monthKey: record});
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const Key('asset_monthly_cashflow_review_card'),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.trending_up, color: _accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '月次キャッシュフロー見直し（${review.year}年）',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '純資産目標 ${_yen(review.netWorthGoal)} と実績、黒字の使い道、'
              '長期スパンでの支出見直しをまとめて確認します。',
              style: theme.textTheme.bodySmall?.copyWith(color: _muted),
            ),
            const SizedBox(height: 16),
            _buildGoalChart(theme),
            const SizedBox(height: 16),
            _buildRuleRow(theme),
            const SizedBox(height: 16),
            _buildMonthTable(theme),
            if (review.categoryExpenses.isNotEmpty) ...[
              const SizedBox(height: 16),
              _buildCategories(theme),
            ],
            const SizedBox(height: 16),
            _buildHorizons(theme),
            const SizedBox(height: 12),
            _buildPaymentConsistency(theme),
          ],
        ),
      ),
    );
  }

  Widget _buildGoalChart(ThemeData theme) {
    final remaining = review.remainingToGoal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '純資産：目標と実績',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            Text(
              '目標 ${_yen(review.netWorthGoal)}',
              style: theme.textTheme.bodySmall?.copyWith(color: _goal),
            ),
            Text(
              review.latestNetWorth == null
                  ? '実績 記録なし'
                  : '実績 ${_signedYen(review.latestNetWorth!)}'
                        '（${review.latestRecorded!.month}月）',
              style: theme.textTheme.bodySmall?.copyWith(color: _accent),
            ),
            if (remaining != null)
              Text(
                '目標まであと ${_yen(remaining)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          key: const Key('asset_monthly_review_goal_chart'),
          height: 160,
          width: double.infinity,
          child: CustomPaint(
            painter: _GoalChartPainter(
              months: review.months,
              goal: review.netWorthGoal,
              actualColor: _accent,
              goalColor: _goal,
              mutedColor: _muted,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final month in review.months)
              Expanded(
                child: Text(
                  '${month.month}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: month.hasRecord || month.isFutureMonth
                        ? _muted
                        : _danger,
                    fontWeight: month.hasRecord
                        ? FontWeight.normal
                        : FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
        if (review.missingMonths.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '記録なし：${review.missingMonths.map((m) => '${m.month}月').join('・')}'
              '（グラフの線はつなげず、0円として扱いません）',
              style: theme.textTheme.labelSmall?.copyWith(color: _danger),
            ),
          ),
      ],
    );
  }

  Widget _buildRuleRow(ThemeData theme) {
    final streak = review.consecutiveSurplusMonths;
    final unlocked = review.eatingOutUnlocked;
    final latestSurplus = review.latestCompletedSurplusMonth;
    final recorded = latestSurplus == null
        ? null
        : _records[latestSurplus.monthKey];
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        Container(
          key: const Key('asset_monthly_review_eating_out_rule'),
          width: 320,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: (unlocked ? _safe : _danger).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                unlocked ? '外食：解禁' : '外食：禁止中',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: unlocked ? _safe : _danger,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '月次収支が黒字3か月連続するまで外食禁止。'
                '現在 $streak / 3か月連続（完了月のみで判定、'
                '赤字・収入未登録・記録なしで途切れます）。',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Container(
          key: const Key('asset_monthly_review_surplus_investment'),
          width: 320,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _accent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '黒字額は株式投資へ',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: _accent,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '毎月の黒字額は基本的に株式投資に回します。'
                '${review.year}年の完了黒字合計 '
                '${_yen(review.surplusToInvestmentYearToDate)}。',
                style: theme.textTheme.bodySmall,
              ),
              if (latestSurplus != null) ...[
                const SizedBox(height: 8),
                if (recorded != null)
                  Text(
                    '${latestSurplus.month}月の黒字 ${_yen(recorded.amount)} は'
                    '投資へ回した記録済みです。',
                    style: theme.textTheme.bodySmall?.copyWith(color: _safe),
                  )
                else
                  FilledButton.tonal(
                    key: const Key(
                      'asset_monthly_review_record_investment_button',
                    ),
                    onPressed: _saving || widget.ownerId == null
                        ? null
                        : () => _recordInvestment(latestSurplus),
                    child: Text(
                      '${latestSurplus.month}月の黒字 '
                      '${_yen(latestSurplus.cashflow!)} を投資へ回したと記録',
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMonthTable(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '月別明細（収入・支出・黒字額）',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        for (final month in review.months) _buildMonthRow(theme, month),
      ],
    );
  }

  Widget _buildMonthRow(ThemeData theme, AssetMonthlyReviewMonth month) {
    final String status;
    final Color statusColor;
    if (month.isFutureMonth) {
      status = '—';
      statusColor = _muted;
    } else if (!month.hasRecord) {
      status = '記録なし';
      statusColor = _danger;
    } else if (month.cashflow == null) {
      status = '収入未登録';
      statusColor = _muted;
    } else if (month.isCurrentMonth) {
      status = '進行中';
      statusColor = _accent;
    } else if (month.isSurplus) {
      status = '黒字';
      statusColor = _safe;
    } else {
      status = '赤字';
      statusColor = _danger;
    }
    String figure(double? value, {bool signed = false}) {
      if (value == null) return '—';
      return signed ? _signedYen(value) : _yen(value);
    }

    return Padding(
      key: Key('asset_monthly_review_row_${month.monthKey}'),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text('${month.month}月', style: theme.textTheme.bodyMedium),
          ),
          Expanded(
            child: Text(
              '純資産 ${figure(month.netWorth, signed: true)} / '
              '収入 ${figure(month.income)} / 支出 ${figure(month.expense)}',
              style: theme.textTheme.bodySmall?.copyWith(color: _muted),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            month.cashflow == null ? status : _signedYen(month.cashflow!),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: month.cashflow == null
                  ? statusColor
                  : (month.isSurplus ? _safe : _danger),
            ),
          ),
          if (month.cashflow != null) ...[
            const SizedBox(width: 6),
            Text(
              status,
              style: theme.textTheme.labelSmall?.copyWith(color: statusColor),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategories(ThemeData theme) {
    final total = review.categoryExpenses.fold<double>(
      0,
      (sum, e) => sum + e.amount,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'カテゴリ別支出（当給料サイクル）',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        for (final entry in review.categoryExpenses.take(8))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    entry.category,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                Text(
                  '${_yen(entry.amount)}'
                  '${total > 0 ? '（${(entry.amount / total * 100).toStringAsFixed(1)}%）' : ''}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildHorizons(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '長期スパンで見直す（3か月〜10年）',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '今日の欲望ではなく、そのスパンで目標に届く月平均黒字と、'
          '記録がある範囲の実績平均を比べます。',
          style: theme.textTheme.bodySmall?.copyWith(color: _muted),
        ),
        const SizedBox(height: 8),
        for (final horizon in review.horizons)
          Padding(
            key: Key('asset_monthly_review_horizon_${horizon.months}'),
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 56,
                  child: Text(horizon.label, style: theme.textTheme.bodyMedium),
                ),
                Expanded(
                  child: Text(
                    horizon.requiredMonthlySurplus == null
                        ? '必要月平均 —'
                        : '必要月平均 ${_yen(horizon.requiredMonthlySurplus!)}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                Text(
                  horizon.averageMonthlyCashflow == null
                      ? '実績平均 記録なし'
                      : '実績平均 ${_signedYen(horizon.averageMonthlyCashflow!)}'
                            '（${horizon.trackedMonths}か月分）',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: (horizon.averageMonthlyCashflow ?? 0) >= 0
                        ? _safe
                        : _danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPaymentConsistency(ThemeData theme) {
    final current = review.currentMonth;
    final diff = review.currentPaymentConsistencyDiff;
    if (current == null || diff == null) {
      return Text(
        '当月の支払予定の内訳は記録がそろっていないため整合確認できません。'
        '余剰残金は上部表示が正です。',
        style: theme.textTheme.labelSmall?.copyWith(color: _muted),
      );
    }
    final consistent = diff.abs() < 1;
    return Text(
      '当月の支払予定 ${_yen(current.scheduledPayment!)} = '
      '支払済 ${_yen(current.paidPayment!)} + 未払い ${_yen(current.unpaidPayment!)}'
      '${consistent ? '（整合）' : '（差 ${_signedYen(diff)}、要確認）'}。'
      '余剰残金は上部表示が正で、この内訳で再計算しません。',
      key: const Key('asset_monthly_review_payment_consistency'),
      style: theme.textTheme.labelSmall?.copyWith(
        color: consistent ? _muted : _danger,
      ),
    );
  }
}

/// 目標線 (水平) と実績線 (記録のある月のみ、欠損で線を切る) の2線グラフ。
class _GoalChartPainter extends CustomPainter {
  const _GoalChartPainter({
    required this.months,
    required this.goal,
    required this.actualColor,
    required this.goalColor,
    required this.mutedColor,
  });

  final List<AssetMonthlyReviewMonth> months;
  final double goal;
  final Color actualColor;
  final Color goalColor;
  final Color mutedColor;

  @override
  void paint(Canvas canvas, Size size) {
    final values = <double>[
      goal,
      0,
      for (final month in months)
        if (month.netWorth != null) month.netWorth!,
    ];
    var minValue = values.reduce(math.min);
    var maxValue = values.reduce(math.max);
    if (maxValue - minValue < 1) {
      maxValue += 1;
      minValue -= 1;
    }
    final padding = (maxValue - minValue) * 0.08;
    minValue -= padding;
    maxValue += padding;

    double xFor(int index) => size.width * (index + 0.5) / months.length;
    double yFor(double value) =>
        size.height * (1 - (value - minValue) / (maxValue - minValue));

    final zeroPaint = Paint()
      ..color = mutedColor.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, yFor(0)), Offset(size.width, yFor(0)), zeroPaint);

    // 目標線 (破線)。
    final goalPaint = Paint()
      ..color = goalColor
      ..strokeWidth = 2;
    const dash = 8.0;
    for (var x = 0.0; x < size.width; x += dash * 2) {
      canvas.drawLine(
        Offset(x, yFor(goal)),
        Offset(math.min(x + dash, size.width), yFor(goal)),
        goalPaint,
      );
    }

    // 実績線。欠損月では線を切る (捏造しない)。
    final actualPaint = Paint()
      ..color = actualColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final dotPaint = Paint()..color = actualColor;
    Path? path;
    for (var i = 0; i < months.length; i++) {
      final value = months[i].netWorth;
      if (value == null) {
        if (path != null) canvas.drawPath(path, actualPaint);
        path = null;
        continue;
      }
      final point = Offset(xFor(i), yFor(value));
      if (path == null) {
        path = Path()..moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawCircle(point, 3.5, dotPaint);
    }
    if (path != null) canvas.drawPath(path, actualPaint);
  }

  @override
  bool shouldRepaint(covariant _GoalChartPainter oldDelegate) =>
      oldDelegate.months != months || oldDelegate.goal != goal;
}
