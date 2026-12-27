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

  /// 不足月を不足項目ごとにまとめた表示 (例:「1月・2月は月末残高・支出、
  /// 5月は月末残高・収入・支出」)。収入実額がある月を「収入も不足」と
  /// 誤解させないため、月ごとに不足項目を明示する。
  String _missingMonthsDescription() {
    final byFields = <String, List<int>>{};
    for (final month in review.missingMonths) {
      byFields
          .putIfAbsent(month.missingFields.join('・'), () => [])
          .add(month.month);
    }
    return byFields.entries
        .map((e) => '${e.value.map((m) => '$m月').join('・')}は${e.key}')
        .join('、');
  }

  /// 純資産推定の方法説明。MF基準の推定月があれば、MFの連携が一部口座
  /// のみ (負債の大半は未連携) であることも明示する。
  String _netWorthEstimateMethodText() {
    const linear =
        '前後の実績月の間を線形補間し、最初の実績月より前の'
        '1月などは最初の2実績月の傾きで外挿';
    if (!review.months.any((m) => m.netWorthEstimateFromMoneyForward)) {
      return '純資産は$linear、';
    }
    return '推定: マネーフォワード連携口座の月末残高に、'
        '未連携分を実績月から補間して加算。'
        'マネーフォワードの連携は銀行など一部口座のみで、アコム等の負債の大半は'
        '未連携のため、MF残高単体は総純資産ではありません（部分カバレッジ）。'
        'MF値が無い月は純資産を$linear、';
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
                        '（${review.latestNetWorthMonth!.month}月）',
              style: theme.textTheme.bodySmall?.copyWith(color: _accent),
            ),
            if (remaining != null)
              Text(
                '目標まであと ${_yen(remaining)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (review.months.any((m) => m.estimatedNetWorth != null))
              Row(
                key: const Key('asset_monthly_review_estimate_legend'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  CustomPaint(
                    size: const Size(20, 10),
                    painter: _DashedLegendPainter(color: _muted),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '推定（破線）',
                    style: theme.textTheme.bodySmall?.copyWith(color: _muted),
                  ),
                ],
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
                    color: month.netWorth != null || month.isFutureMonth
                        ? _muted
                        : _danger,
                    fontWeight: month.netWorth != null
                        ? FontWeight.normal
                        : FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
        if (review.missingMonths.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '推定補完：${_missingMonthsDescription()}'
              'は不足項目を他月の実績からの推定値で補っています'
              '（${_netWorthEstimateMethodText()}'
              '収入・支出は実績月の平均、破線・「≈」表示）。'
              '給与明細実額がある月の収入は実額のまま表示し、'
              '推定で上書きしません。推定は黒字判定・連続黒字・投資原資に'
              '含めません。',
              key: const Key('asset_monthly_review_estimate_note'),
              style: theme.textTheme.labelSmall?.copyWith(color: _muted),
            ),
          ),
          Container(
            key: const Key('asset_monthly_review_missing_data_request'),
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _danger.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'データ追加のお願い：${_missingMonthsDescription()}'
              'の実データが不足しています（不足項目は上記のとおりで、'
              '収入実額がある月は収入の追加は不要です）。'
              '実データを追加すると推定値は自動で実績に置き換わり、'
              '支出がそろった月から黒字判定の対象になります。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: _danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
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
          constraints: const BoxConstraints(maxWidth: 320),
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
                '赤字・収入未登録・記録なしで途切れます）。'
                '${_currentMonthProgressText()}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Container(
          key: const Key('asset_monthly_review_surplus_investment'),
          constraints: const BoxConstraints(maxWidth: 320),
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

  String _currentMonthProgressText() {
    final current = review.currentMonth;
    if (current?.cashflow == null) return '';
    final source = current!.fromSalaryCycle ? '給料サイクル連携' : '当月記録';
    return '当月は進行中で${current.isSurplus ? '黒字' : '赤字'}'
        ' ${_signedYen(current.cashflow!)}（$source、完了後に判定へ反映）。';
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
      status = month.hasEstimate ? '推定' : '記録なし';
      statusColor = month.hasEstimate ? _muted : _danger;
    } else if (month.cashflow == null && month.expense == null) {
      // 収入実額はあるが支出不明: 黒字判定はしない。
      status = '支出未登録';
      statusColor = _muted;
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

    // 項目ごとに実額/推定を分けて表示する (収入実額+純資産・支出推定の
    // 混在月でも、実額を推定表示に丸めない)。
    String item(
      String label,
      double? actual,
      double? estimate, {
      bool signed = false,
      String suffix = '',
    }) {
      if (actual != null) {
        return '$label ${figure(actual, signed: signed)}$suffix';
      }
      if (estimate != null) {
        return '$label ≈${figure(estimate, signed: signed)}（推定）';
      }
      return '$label —';
    }

    final detail = [
      item(
        '純資産${month.netWorthIsCurrentValue ? '（現在値）' : ''}',
        month.netWorth,
        month.estimatedNetWorth,
        signed: true,
      ),
      item(
        '収入',
        month.income,
        month.estimatedIncome,
        suffix: month.fromSalaryCycle
            ? '（給料サイクル連携）'
            : month.incomeFromPayslip
            ? '（給与明細実額）'
            : '',
      ),
      item('支出', month.expense, month.estimatedExpense),
    ].join(' / ');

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
              detail,
              style: theme.textTheme.bodySmall?.copyWith(
                color: _muted,
                fontStyle: month.hasEstimate && month.income == null
                    ? FontStyle.italic
                    : FontStyle.normal,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            month.cashflow != null
                ? _signedYen(month.cashflow!)
                : month.estimatedCashflow != null
                ? '≈${_signedYen(month.estimatedCashflow!)}'
                : status,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: month.cashflow == null
                  ? statusColor
                  : (month.isSurplus ? _safe : _danger),
            ),
          ),
          if (month.cashflow != null || month.hasEstimate) ...[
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
    final children = <Widget>[];
    if (current == null || diff == null) {
      children.add(
        Text(
          '当月の支払予定の内訳は記録がそろっていないため整合確認できません。'
          '余剰残金は上部表示が正です。',
          style: theme.textTheme.labelSmall?.copyWith(color: _muted),
        ),
      );
    } else {
      final consistent = diff.abs() < 1;
      children.add(
        Text(
          '当月の支払予定 ${_yen(current.scheduledPayment!)} = '
          '支払済 ${_yen(current.paidPayment!)} + 未払い ${_yen(current.unpaidPayment!)}'
          '${consistent ? '（整合）' : '（差 ${_signedYen(diff)}、要確認）'}。'
          '余剰残金は上部表示が正で、この内訳で再計算しません。',
          key: const Key('asset_monthly_review_payment_consistency'),
          style: theme.textTheme.labelSmall?.copyWith(
            color: consistent ? _muted : _danger,
          ),
        ),
      );
    }
    // 余剰側未払い (給与サイクル分) の内訳。支払予定表の当月未払いとは
    // 集計範囲が違う (翌月分・既定支払額・au期日経過分を含む) ため、
    // 差額の理由をここで明示して整合させる。
    if (review.surplusUnpaidTotal != null) {
      final surplusDiff = review.surplusUnpaidDiff;
      children.add(const SizedBox(height: 8));
      children.add(
        Text(
          '余剰残金で引く未払い ${_yen(review.surplusUnpaidTotal!)}'
          '（給与サイクル分）の内訳:',
          key: const Key('asset_monthly_review_surplus_unpaid_breakdown'),
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      for (final entry in review.surplusUnpaidBreakdown) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${entry.paymentDate.month}/${entry.paymentDate.day} '
                    '${entry.accountName}'
                    '${entry.usedDefaultAmount ? '（既定支払額で集計）' : ''}'
                    '${entry.outsideScheduleTable ? '（期日経過・表外）' : ''}',
                    style: theme.textTheme.labelSmall?.copyWith(color: _muted),
                  ),
                ),
                Text(
                  _yen(entry.amount),
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        );
      }
      if (surplusDiff != null && surplusDiff.abs() >= 1) {
        children.add(
          Text(
            '支払予定表の当月未払いとの差 ${_signedYen(surplusDiff)} は、'
            '余剰側が給与サイクル分（翌月分を含む）・推定行の既定支払額・'
            'au期日経過分まで含む集計範囲の違いです。',
            style: theme.textTheme.labelSmall?.copyWith(color: _muted),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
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
        if (month.displayNetWorth != null) month.displayNetWorth!,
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

    // 推定線 (破線・グレー)。実績月へ接続して見せるが実績線とは区別する。
    final estimatePaint = Paint()
      ..color = mutedColor
      ..strokeWidth = 2;
    Offset? previous;
    for (var i = 0; i < months.length; i++) {
      final month = months[i];
      final value = month.displayNetWorth;
      if (value == null || month.isFutureMonth) {
        previous = null;
        continue;
      }
      final point = Offset(xFor(i), yFor(value));
      final isEstimateSegment =
          month.hasEstimate || (i > 0 && months[i - 1].hasEstimate);
      if (previous != null && isEstimateSegment) {
        _drawDashedLine(canvas, previous, point, estimatePaint);
      }
      if (month.hasEstimate) {
        canvas.drawCircle(
          point,
          3,
          Paint()
            ..color = mutedColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
      previous = point;
    }
  }

  void _drawDashedLine(Canvas canvas, Offset from, Offset to, Paint paint) {
    final delta = to - from;
    final length = delta.distance;
    if (length == 0) return;
    const dash = 5.0;
    final direction = delta / length;
    for (var start = 0.0; start < length; start += dash * 2) {
      canvas.drawLine(
        from + direction * start,
        from + direction * math.min(start + dash, length),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GoalChartPainter oldDelegate) =>
      oldDelegate.months != months || oldDelegate.goal != goal;
}

/// 凡例用の短い破線 (グラフの推定線と同じ見た目)。
class _DashedLegendPainter extends CustomPainter {
  _DashedLegendPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    final y = size.height / 2;
    const dash = 5.0;
    for (var x = 0.0; x < size.width; x += dash * 2) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dash, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLegendPainter oldDelegate) =>
      oldDelegate.color != color;
}
