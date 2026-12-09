import 'package:flutter/material.dart';

import '../services/monthly_debt_repayment_monitor_service.dart';

/// `/asset-management` の「今月の借金返済モニター」カード。
///
/// 返済件数・実返済額・予定額・未払額・期限超過・残債前月比・禁借金連続日数を
/// 1カードへ集約し、ワンタップで月次スナップショットを更新できるようにする。
class MonthlyDebtRepaymentMonitorCard extends StatelessWidget {
  final MonthlyDebtRepaymentMonitorSummary summary;
  final bool isSavingSnapshot;
  final VoidCallback? onSaveSnapshot;

  const MonthlyDebtRepaymentMonitorCard({
    super.key,
    required this.summary,
    this.isSavingSnapshot = false,
    this.onSaveSnapshot,
  });

  @override
  Widget build(BuildContext context) {
    final badge = _statusStyle(summary.status);
    final delta = summary.monthOverMonthDebtDelta;
    final ratioPct = (summary.repaymentProgressRatio * 100).round();

    return Container(
      key: const Key('monthly_debt_repayment_monitor_card'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: badge.color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.track_changes, color: badge.color, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '今月の借金返済モニター',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badge.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badge.label,
                  style: TextStyle(
                    color: badge.color,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: summary.repaymentProgressRatio,
                    minHeight: 7,
                    backgroundColor: const Color(0xFFE2E8F0),
                    valueColor: AlwaysStoppedAnimation<Color>(badge.color),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  '返済進捗 ${summary.paidDebtCount}/${summary.totalDebtCount}件 ($ratioPct%)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF334155),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _chip(
                label: '今月返済済',
                value: _yen(summary.actualPaidTotal),
                color: const Color(0xFF0F766E),
              ),
              _chip(
                label: '今月予定',
                value: _yen(summary.scheduledPaymentTotal),
                color: const Color(0xFF4F46E5),
              ),
              _chip(
                label: '未払返済',
                value: _yen(summary.unpaidPaymentTotal),
                color: summary.unpaidPaymentTotal > 0
                    ? const Color(0xFFD97706)
                    : const Color(0xFF059669),
              ),
              _chip(
                label: '期限超過',
                value: '${summary.overduePaymentCount}件',
                color: summary.overduePaymentCount > 0
                    ? const Color(0xFFB91C1C)
                    : const Color(0xFF059669),
              ),
              _chip(
                label: '残債総額',
                value: delta == null
                    ? _yen(summary.totalDebtBalance)
                    : '${_yen(summary.totalDebtBalance)} (${_signedYen(delta)})',
                color: delta == null
                    ? const Color(0xFF334155)
                    : (delta <= 0
                        ? const Color(0xFF059669)
                        : const Color(0xFFB91C1C)),
              ),
              _chip(
                label: '新規借入ゼロ',
                value: summary.noNewDebtStreakDays == null
                    ? '未確認'
                    : '${summary.noNewDebtStreakDays}日',
                color: const Color(0xFF0369A1),
              ),
            ],
          ),
          if (onSaveSnapshot != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                key: const Key('monthly_debt_monitor_save_snapshot_button'),
                onPressed: isSavingSnapshot ? null : onSaveSnapshot,
                icon: isSavingSnapshot
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync, size: 16),
                label: Text(
                  isSavingSnapshot ? 'スナップショット保存中...' : '月次スナップショットを更新',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  ({String label, Color color}) _statusStyle(MonthlyDebtMonitorStatus status) {
    return switch (status) {
      MonthlyDebtMonitorStatus.noDebt => (
          label: '負債なし',
          color: const Color(0xFF059669),
        ),
      MonthlyDebtMonitorStatus.completed => (
          label: '今月返済完了',
          color: const Color(0xFF059669),
        ),
      MonthlyDebtMonitorStatus.overdueAlert => (
          label: '期限超過あり',
          color: const Color(0xFFB91C1C),
        ),
      MonthlyDebtMonitorStatus.balanceIncreasingAlert => (
          label: '残債増加警戒',
          color: const Color(0xFFB91C1C),
        ),
      MonthlyDebtMonitorStatus.inProgress => (
          label: '返済進行中',
          color: const Color(0xFFD97706),
        ),
    };
  }

  static String _yen(double value) {
    final rounded = value.round();
    final digits = rounded.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return '${rounded < 0 ? '-' : ''}¥$buffer';
  }

  static String _signedYen(double value) {
    final rounded = value.round();
    if (rounded == 0) return '±¥0';
    return '${rounded > 0 ? '+' : '−'}${_yen(rounded.abs().toDouble())}';
  }
}
