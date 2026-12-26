import 'package:flutter/material.dart';

import '../services/asset_net_worth_panel_service.dart';

/// 純資産パネル (Issue #2473)。
///
/// 純サービス [AssetNetWorthPanelService] の結果 ([AssetNetWorthPanel]) を受け取り、
/// 「純資産」「前月比 ±¥ / ±%」「最大6点の月次スパークライン」を描画する
/// 自己完結ウィジェット。ページ状態へ依存しないため単体検証できる。
class AssetNetWorthPanelCard extends StatelessWidget {
  const AssetNetWorthPanelCard({
    super.key,
    required this.panel,
    this.currencyFormatter,
  });

  final AssetNetWorthPanel panel;

  /// 金額整形 (ページの `_formatYen` を渡す)。null なら簡易整形。
  final String Function(double value)? currencyFormatter;

  static const Color _positive = Color(0xFF0D9488);
  static const Color _negative = Color(0xFFB91C1C);
  static const Color _accent = Color(0xFF2563EB);
  static const Color _muted = Color(0xFF6B7280);

  String _yen(double v) {
    final f = currencyFormatter;
    if (f != null) return f(v);
    return '¥${v.round()}';
  }

  String _signedYen(double v) => '${v >= 0 ? '+' : '-'}${_yen(v.abs())}';

  String _monthLabel(String monthKey) {
    final parts = monthKey.split('-');
    if (parts.length < 2) return monthKey;
    final m = int.tryParse(parts[1]);
    return m == null ? monthKey : '$m月';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!panel.hasData) return const SizedBox.shrink();

    final net = panel.netWorth!;
    final netColor = net < 0 ? _negative : _positive;

    return Card(
      key: const Key('asset_net_worth_panel_card'),
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.savings_outlined, color: _accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '純資産',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                if (panel.monthKey != null)
                  Text(
                    _monthLabel(panel.monthKey!),
                    style: theme.textTheme.labelSmall?.copyWith(color: _muted),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '資産合計 − 負債合計',
              style: theme.textTheme.bodySmall?.copyWith(color: _muted),
            ),
            const SizedBox(height: 12),
            Text(
              _yen(net),
              key: const Key('asset_net_worth_value'),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: netColor,
              ),
            ),
            const SizedBox(height: 8),
            _buildDeltaRow(theme),
            if (panel.positiveAssetTotal != null &&
                panel.liabilityTotal != null) ...[
              const SizedBox(height: 10),
              _buildBreakdown(theme),
            ],
            if (panel.hasSparkline) ...[
              const SizedBox(height: 14),
              _buildSparkline(theme),
            ],
            if (panel.hasYear2026Trend) ...[
              const SizedBox(height: 16),
              _buildYear2026Trend(theme),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDeltaRow(ThemeData theme) {
    if (!panel.hasDelta) {
      return Text(
        '前月のデータが無いため前月比を表示できません。',
        key: const Key('asset_net_worth_delta_missing'),
        style: theme.textTheme.bodySmall?.copyWith(color: _muted),
      );
    }
    final delta = panel.deltaAmount!;
    final color = delta >= 0 ? _positive : _negative;
    // 前月比はフィンテック系ダッシュボードの定番である「変化ピル」で出す。
    // 数値・文言・色分け (±で色を変える) は従来どおりで、背景の帯だけを足す。
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        key: const Key('asset_net_worth_delta'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            delta >= 0 ? Icons.trending_up : Icons.trending_down,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 6),
          Text(
            '前月比 ',
            style: theme.textTheme.bodySmall?.copyWith(color: _muted),
          ),
          Text(
            _signedYen(delta),
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700, color: color),
          ),
          const SizedBox(width: 8),
          Text(
            panel.hasDeltaPercent
                ? '(${panel.deltaPercent! >= 0 ? '+' : ''}'
                    '${panel.deltaPercent!.toStringAsFixed(1)}%)'
                : '(—)',
            key: const Key('asset_net_worth_delta_percent'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: panel.hasDeltaPercent ? color : _muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdown(ThemeData theme) {
    final assets = panel.positiveAssetTotal!;
    final liabilities = panel.liabilityTotal!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _chip(theme, '資産', _yen(assets), _positive),
            _chip(theme, '負債', _yen(liabilities), _negative),
          ],
        ),
        if (assets + liabilities > 0) ...[
          const SizedBox(height: 10),
          _buildRatioBar(theme, assets, liabilities),
        ],
      ],
    );
  }

  /// 資産と負債の構成比バー。
  ///
  /// Money Forward ME の資産タブが内訳の割合を常時表示する定番表現。
  /// 割合は表示中の資産合計と負債合計だけから求める構成比で、純資産の
  /// 計算とは無関係の装飾。金額の正は上のチップであり、バーと % は
  /// 比率だけを伝える。
  Widget _buildRatioBar(ThemeData theme, double assets, double liabilities) {
    final total = assets + liabilities;
    final assetShare = (assets / total).clamp(0.0, 1.0);
    final liabilityShare = (liabilities / total).clamp(0.0, 1.0);
    // 幅はピクセル計算ではなく flex 比で配分する。ピクセル幅の SizedBox を
    // 並べると、狭幅レイアウトやテストフォント (実フォントより字幅が広い)
    // の環境で端数のあふれや Row overflow になるため。ラベルも Expanded +
    // ellipsis で、どんな幅でも overflow しない形にする。
    final assetFlex = (assetShare * 1000).round().clamp(0, 1000);
    final liabilityFlex = 1000 - assetFlex;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          key: const Key('asset_net_worth_ratio_bar'),
          borderRadius: BorderRadius.circular(999),
          child: Row(
            children: [
              if (assetFlex > 0)
                Expanded(
                  flex: assetFlex,
                  child: const SizedBox(
                    height: 10,
                    child: ColoredBox(color: _positive),
                  ),
                ),
              if (liabilityFlex > 0)
                Expanded(
                  flex: liabilityFlex,
                  child: const SizedBox(
                    height: 10,
                    child: ColoredBox(color: _negative),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                '資産 ${_percentLabel(assetShare)}',
                key: const Key('asset_net_worth_asset_share'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: _positive,
                ),
              ),
            ),
            Expanded(
              child: Text(
                '負債 ${_percentLabel(liabilityShare)}',
                key: const Key('asset_net_worth_liability_share'),
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: _negative,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _percentLabel(double share) => '${(share * 100).toStringAsFixed(1)}%';

  Widget _chip(ThemeData theme, String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Wrap(
        children: [
          Text(
            '$label ',
            style: theme.textTheme.labelSmall?.copyWith(color: _muted),
          ),
          Text(
            value,
            style: theme.textTheme.labelSmall
                ?.copyWith(fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildYear2026Trend(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '2026年月次推移',
          key: const Key('asset_year2026_trend_title'),
          style: theme.textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            _legend(theme, '総資産', _positive),
            _legend(theme, '負債', _negative),
            _legend(theme, '純資産', _accent),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          key: const Key('asset_year2026_trend_chart'),
          height: 150,
          width: double.infinity,
          child: CustomPaint(
            painter: _Year2026TrendPainter(points: panel.year2026Trend),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (var m = 1; m <= 12; m++)
              Expanded(
                child: Text(
                  '$m月',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: _muted, fontSize: 10),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '月次スナップショット${panel.year2026DataMonths}/12か月分。'
          'データのない月は欠損として線を引いていません。',
          key: const Key('asset_year2026_trend_note'),
          style: theme.textTheme.labelSmall?.copyWith(color: _muted),
        ),
      ],
    );
  }

  Widget _legend(ThemeData theme, String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 14, height: 3, color: color),
        const SizedBox(width: 4),
        Text(label, style: theme.textTheme.labelSmall),
      ],
    );
  }

  Widget _buildSparkline(ThemeData theme) {
    final first = panel.sparkline.first;
    final last = panel.sparkline.last;
    final rising = last.netWorth >= first.netWorth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '月次データ${panel.sparkline.length}点の推移',
          style: theme.textTheme.labelSmall?.copyWith(color: _muted),
        ),
        const SizedBox(height: 6),
        SizedBox(
          key: const Key('asset_net_worth_sparkline'),
          height: 44,
          width: double.infinity,
          child: CustomPaint(
            painter: _NetWorthSparklinePainter(
              values: [for (final p in panel.sparkline) p.netWorth],
              color: rising ? _positive : _negative,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _monthLabel(first.monthKey),
              style: theme.textTheme.labelSmall?.copyWith(color: _muted),
            ),
            Text(
              _monthLabel(last.monthKey),
              style: theme.textTheme.labelSmall?.copyWith(color: _muted),
            ),
          ],
        ),
      ],
    );
  }
}

/// 2026年月次推移 (総資産・負債・純資産) の折れ線描画。欠損月で線を切る。
class _Year2026TrendPainter extends CustomPainter {
  _Year2026TrendPainter({required this.points});

  final List<AssetMonthlyTrendPoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final values = <double>[0];
    for (final p in points) {
      for (final v in [p.positiveAssetTotal, p.liabilityTotal, p.netWorth]) {
        if (v != null && v.isFinite) values.add(v);
      }
    }
    var minV = values.reduce((a, b) => a < b ? a : b);
    var maxV = values.reduce((a, b) => a > b ? a : b);
    if ((maxV - minV).abs() < 1e-9) {
      maxV += 1;
      minV -= 1;
    }
    const pad = 6.0;
    Offset at(int month, double value) {
      final x = pad + (size.width - pad * 2) * (month - 1) / 11;
      final y = pad +
          (size.height - pad * 2) * (1 - (value - minV) / (maxV - minV));
      return Offset(x, y);
    }

    // ゼロライン
    final zeroY = at(1, 0).dy;
    canvas.drawLine(
      Offset(pad, zeroY),
      Offset(size.width - pad, zeroY),
      Paint()
        ..color = const Color(0xFF9CA3AF)
        ..strokeWidth = 1,
    );

    void series(double? Function(AssetMonthlyTrendPoint) pick, Color color) {
      Offset? prev;
      for (final p in points) {
        final v = pick(p);
        if (v == null || !v.isFinite) {
          prev = null;
          continue;
        }
        final cur = at(p.month, v);
        if (prev != null) {
          canvas.drawLine(
            prev,
            cur,
            Paint()
              ..color = color
              ..strokeWidth = 2
              ..strokeCap = StrokeCap.round,
          );
        }
        canvas.drawCircle(cur, 2.5, Paint()..color = color);
        prev = cur;
      }
    }

    series((p) => p.positiveAssetTotal, AssetNetWorthPanelCard._positive);
    series((p) => p.liabilityTotal, AssetNetWorthPanelCard._negative);
    series((p) => p.netWorth, AssetNetWorthPanelCard._accent);
  }

  @override
  bool shouldRepaint(covariant _Year2026TrendPainter old) =>
      old.points != points;
}

/// 外部依存なしのミニスパークライン描画。
class _NetWorthSparklinePainter extends CustomPainter {
  _NetWorthSparklinePainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2 || size.width <= 0 || size.height <= 0) return;

    final minV = values.reduce((a, b) => a < b ? a : b);
    final maxV = values.reduce((a, b) => a > b ? a : b);
    final span = maxV - minV;
    // 全点が同値だと span=0 → 0 除算になるため中央に water line を引く。
    final flat = span.abs() < 1e-9;

    final dx = size.width / (values.length - 1);
    Offset pointAt(int i) {
      final y = flat
          ? size.height / 2
          : size.height - ((values[i] - minV) / span) * size.height;
      return Offset(dx * i, y);
    }

    final path = Path()..moveTo(pointAt(0).dx, pointAt(0).dy);
    for (var i = 1; i < values.length; i++) {
      final p = pointAt(i);
      path.lineTo(p.dx, p.dy);
    }

    // 線の下をグラデーションで面塗りし、推移の「量感」を読めるようにする
    // (家計簿・資産管理ダッシュボードのエリアチャートの定番表現)。
    // 塗りは装飾のみで、値そのものや軸の意味は変えない。
    final fillPath = Path.from(path)
      ..lineTo(pointAt(values.length - 1).dx, size.height)
      ..lineTo(pointAt(0).dx, size.height)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: 0.25),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawPath(fillPath, fillPaint);

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // 始点は控えめに、最終点は従来どおり強調する。
    final firstP = pointAt(0);
    canvas.drawCircle(
      firstP,
      2,
      Paint()..color = color.withValues(alpha: 0.55),
    );
    final lastP = pointAt(values.length - 1);
    canvas.drawCircle(lastP, 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _NetWorthSparklinePainter old) =>
      old.color != color || !_sameValues(old.values, values);

  static bool _sameValues(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
