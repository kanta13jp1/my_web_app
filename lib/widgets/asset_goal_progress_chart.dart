import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/asset_chart_axis_labels.dart';
import '../services/asset_goal_progress_service.dart';

/// グラフに表示する指標。
enum AssetGoalProgressMetric {
  /// 純資産（目標ライン: 純資産目標額）。
  netWorth,

  /// 総負債（目標ライン: ¥0 = 完済）。
  totalLiabilities,
}

/// 「借金全額返済」と「純資産目標」への日次進捗カード。
///
/// データは資産管理ページが読み込んだ日次スナップショット
/// （`yyyy-MM-dd` -> 口座名 -> 符号付き残高）をそのまま受け取り、
/// 系列計算は [AssetGoalProgressService] に委譲する。
class AssetGoalProgressChart extends StatefulWidget {
  const AssetGoalProgressChart({
    super.key,
    required this.dailyRecords,
    this.today,
    this.service = const AssetGoalProgressService(),
  });

  /// 日次スナップショット（ページの `_assetData` と同形式）。
  final Map<String, Map<String, double>> dailyRecords;

  /// 系列の末日。省略時は今日。テスト用に差し替え可能。
  final DateTime? today;

  final AssetGoalProgressService service;

  @override
  State<AssetGoalProgressChart> createState() => _AssetGoalProgressChartState();
}

class _AssetGoalProgressChartState extends State<AssetGoalProgressChart> {
  static const Color _netWorthColor = Color(0xFF2563EB);
  static const Color _liabilitiesColor = Color(0xFFDC2626);
  static const Color _goalColor = Color(0xFF0D9488);
  static const Color _borderColor = Color(0xFFE2E8F0);
  static const Color _subTextColor = Color(0xFF64748B);

  AssetGoalProgressMetric _metric = AssetGoalProgressMetric.netWorth;

  /// ページ内の日時推移グラフの既定（6か月）に合わせ、既定は180日。
  AssetGoalProgressRange _range = AssetGoalProgressRange.days180;

  @override
  Widget build(BuildContext context) {
    final progress = widget.service.build(
      dailyRecords: widget.dailyRecords,
      endDate: widget.today ?? DateTime.now(),
    );
    return Container(
      key: const Key('asset_goal_progress_chart'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.start,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '目標進捗',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        height: 1.4,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '借金全額返済と純資産1,000万円への日次進捗です。',
                      style: TextStyle(
                        fontSize: 11,
                        color: _subTextColor,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
                if (progress.lastRecordDate != null)
                  Text(
                    '最終記録 ${DateFormat('yyyy/MM/dd').format(progress.lastRecordDate!)}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: _subTextColor,
                      fontWeight: FontWeight.w700,
                      height: 1.5,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (!progress.hasData)
            const Text(
              '残高を記録すると、目標への進捗がここに表示されます。',
              key: Key('asset_goal_progress_no_data'),
              style: TextStyle(
                fontSize: 12,
                color: _subTextColor,
                fontWeight: FontWeight.w700,
                height: 1.5,
              ),
            )
          else ...[
            _buildHeadlineStats(progress),
            const SizedBox(height: 12),
            if (!progress.hasEnoughData)
              Container(
                key: const Key('asset_goal_progress_empty'),
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _borderColor),
                ),
                child: const Text(
                  '記録が2日分たまると推移グラフを表示します。残高を記録するたびにグラフが伸びていきます。',
                  style: TextStyle(
                    fontSize: 12,
                    color: _subTextColor,
                    fontWeight: FontWeight.w700,
                    height: 1.5,
                  ),
                ),
              )
            else ...[
              _buildControls(),
              const SizedBox(height: 12),
              SizedBox(height: 240, child: _buildChart(progress)),
              const SizedBox(height: 10),
              _buildLegend(),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildHeadlineStats(AssetGoalProgress progress) {
    final latest = progress.latest!;
    final remaining = progress.remainingToGoal!;
    final delta = progress.previousDayNetWorthDelta;
    return Wrap(
      spacing: 18,
      runSpacing: 10,
      children: [
        _stat(
          label: '現在の純資産',
          value: _yen(latest.netWorth),
          color: latest.netWorth < 0 ? _liabilitiesColor : _netWorthColor,
        ),
        _stat(
          label: '目標まであと',
          value: remaining <= 0 ? '目標達成' : _yen(remaining),
          color: _goalColor,
        ),
        _stat(
          label: '純資産の進捗率',
          value: _percent(progress.netWorthProgressRatio),
          color: _netWorthColor,
        ),
        _stat(
          label: '総負債の削減率',
          value: _percent(progress.debtReductionRatio),
          color: _liabilitiesColor,
          note: '記録初日比',
        ),
        _stat(
          label: '前日比（純資産）',
          value: delta == null ? '—' : _signedYen(delta),
          color:
              delta != null && delta < 0 ? _liabilitiesColor : _netWorthColor,
        ),
      ],
    );
  }

  Widget _stat({
    required String label,
    required String value,
    required Color color,
    String? note,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: _subTextColor,
            fontWeight: FontWeight.w700,
            height: 1.4,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            color: color,
            fontWeight: FontWeight.w900,
            height: 1.4,
          ),
        ),
        if (note != null)
          Text(
            note,
            style: const TextStyle(
              fontSize: 10,
              color: _subTextColor,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
      ],
    );
  }

  Widget _buildControls() {
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SegmentedButton<AssetGoalProgressMetric>(
          key: const Key('asset_goal_progress_metric_toggle'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: AssetGoalProgressMetric.netWorth,
              label: Text('純資産'),
            ),
            ButtonSegment(
              value: AssetGoalProgressMetric.totalLiabilities,
              label: Text('総負債'),
            ),
          ],
          selected: {_metric},
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) {
              setState(() => _metric = selection.first);
            }
          },
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final range in AssetGoalProgressRange.values)
              ChoiceChip(
                label: Text(_rangeLabel(range)),
                selected: _range == range,
                onSelected: (_) => setState(() => _range = range),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
      ],
    );
  }

  String _rangeLabel(AssetGoalProgressRange range) {
    switch (range) {
      case AssetGoalProgressRange.all:
        return '全期間';
      case AssetGoalProgressRange.days180:
        return '180日';
      case AssetGoalProgressRange.days90:
        return '90日';
      case AssetGoalProgressRange.days30:
        return '30日';
    }
  }

  Widget _buildLegend() {
    final isNetWorth = _metric == AssetGoalProgressMetric.netWorth;
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      children: [
        _legendDot(
          isNetWorth ? '純資産' : '総負債',
          isNetWorth ? _netWorthColor : _liabilitiesColor,
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 20,
              height: 2,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var index = 0; index < 3; index++)
                    Container(width: 5, height: 2, color: _goalColor),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                isNetWorth ? '目標 ¥1,000万' : '目標 ¥0（完済）',
                style: const TextStyle(
                  fontSize: 11,
                  color: Color(0xFF334155),
                  fontWeight: FontWeight.w700,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _legendDot(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: Color(0xFF334155),
              fontWeight: FontWeight.w700,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildChart(AssetGoalProgress progress) {
    final points = progress.window(_range);
    final isNetWorth = _metric == AssetGoalProgressMetric.netWorth;
    final goalValue = isNetWorth ? progress.netWorthGoal : 0.0;
    double valueOf(AssetGoalProgressDay day) =>
        isNetWorth ? day.netWorth : day.totalLiabilities;

    var minValue = valueOf(points.first);
    var maxValue = valueOf(points.first);
    for (final point in points) {
      minValue = math.min(minValue, valueOf(point));
      maxValue = math.max(maxValue, valueOf(point));
    }
    final double minY;
    final double maxY;
    if (isNetWorth) {
      // 0 と目標ラインを必ず含め、現在地と目標の距離が読める軸にする。
      final lo = math.min(0.0, minValue);
      final hi = math.max(goalValue, maxValue);
      final padding = (hi - lo) * 0.06;
      minY = lo - padding;
      maxY = hi + padding;
    } else {
      minY = 0;
      maxY = maxValue <= 0 ? 10000 : maxValue * 1.1;
    }
    final labelIndices = assetChartDateLabelIndices(points.length);
    final seriesColor = isNetWorth ? _netWorthColor : _liabilitiesColor;

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: math.max(1, points.length - 1).toDouble(),
        minY: minY,
        maxY: maxY,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (value) => FlLine(
            color: value == 0 ? _subTextColor : _borderColor,
            strokeWidth: value == 0 ? 1.2 : 0.8,
          ),
        ),
        borderData: FlBorderData(
          show: true,
          border: Border.all(color: _borderColor),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 56,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                space: 8,
                child: Text(
                  _compactYen(value),
                  style: const TextStyle(fontSize: 10, height: 1.5),
                ),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              getTitlesWidget: (value, meta) {
                final index = value.round();
                if ((value - index).abs() > 0.01 ||
                    !labelIndices.contains(index) ||
                    index < 0 ||
                    index >= points.length) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    DateFormat('M/d').format(points[index].date),
                    style: const TextStyle(fontSize: 10, height: 1.5),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          enabled: true,
          touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItems: (spots) => spots.map((spot) {
              // ツールチップは系列（barIndex 0）だけに付け、目標ラインには
              // 付けない。返却リストの長さは spots と一致させる。
              if (spot.barIndex != 0) {
                return null;
              }
              final index = spot.x.round();
              if (index < 0 || index >= points.length) {
                return null;
              }
              final point = points[index];
              return LineTooltipItem(
                '${DateFormat('yyyy/MM/dd').format(point.date)}\n'
                '${isNetWorth ? '純資産' : '総負債'} ${_yen(valueOf(point))}',
                TextStyle(
                  color: seriesColor,
                  fontWeight: FontWeight.bold,
                  height: 1.5,
                ),
              );
            }).toList(),
          ),
          handleBuiltInTouches: true,
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var index = 0; index < points.length; index++)
                FlSpot(index.toDouble(), valueOf(points[index])),
            ],
            isCurved: false,
            color: seriesColor,
            barWidth: 2.5,
            isStrokeCapRound: true,
            dotData: FlDotData(show: points.length <= 31),
            belowBarData: BarAreaData(
              show: true,
              color: seriesColor.withValues(alpha: 0.08),
            ),
          ),
          LineChartBarData(
            spots: [
              FlSpot(0, goalValue),
              FlSpot(math.max(1, points.length - 1).toDouble(), goalValue),
            ],
            isCurved: false,
            color: _goalColor,
            barWidth: 1.5,
            dashArray: const [6, 4],
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(show: false),
          ),
        ],
      ),
    );
  }

  String _yen(double value) =>
      '¥${NumberFormat('#,##0').format(value.round())}';

  String _signedYen(double value) {
    final sign = value >= 0 ? '+' : '-';
    return '$sign¥${NumberFormat('#,##0').format(value.abs().round())}';
  }

  String _percent(double? ratio) {
    if (ratio == null) {
      return '—';
    }
    return '${(ratio * 100).toStringAsFixed(1)}%';
  }

  String _compactYen(double value) {
    final sign = value < 0 ? '-' : '';
    final absolute = value.abs();
    if (absolute >= 100000000) {
      return '$sign¥${(absolute / 100000000).toStringAsFixed(1)}億';
    }
    if (absolute >= 10000) {
      return '$sign¥${(absolute / 10000).toStringAsFixed(0)}万';
    }
    return '$sign¥${absolute.round()}';
  }
}
