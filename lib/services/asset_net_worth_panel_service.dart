import '../models/asset_liability_workbook.dart';

/// スパークライン 1 点分の純資産。
class AssetNetWorthPoint {
  /// `yyyy-MM` 形式。
  final String monthKey;
  final double netWorth;

  const AssetNetWorthPoint({required this.monthKey, required this.netWorth});
}

/// 2026年月次推移グラフの1か月分。データが無い月は全項目 null (欠損)。
class AssetMonthlyTrendPoint {
  final int month;
  final double? positiveAssetTotal;
  final double? liabilityTotal;
  final double? netWorth;

  const AssetMonthlyTrendPoint({
    required this.month,
    this.positiveAssetTotal,
    this.liabilityTotal,
    this.netWorth,
  });

  bool get hasData => netWorth != null;
}

/// 純資産パネル (Issue #2473) の集計結果。
///
/// 「資産合計 − 負債合計 = 純資産」「前月比 ±¥ / ±%」「直近 N 月のスパークライン」
/// を 1 つにまとめる。
class AssetNetWorthPanel {
  /// 最新月の純資産。データが無ければ null。
  final double? netWorth;

  /// 最新月の資産合計 / 負債合計 (内訳表示用)。
  final double? positiveAssetTotal;
  final double? liabilityTotal;

  /// 最新月の monthKey。
  final String? monthKey;

  /// 前月の純資産。前月データが無ければ null。
  final double? previousNetWorth;

  /// 前月比 (±¥)。前月データが無ければ null。
  final double? deltaAmount;

  /// 前月比 (±%)。**前月が正の値のときだけ**算出する。
  ///
  /// 前月が 0 だと除算不能、負だと符号の意味が反転する
  /// (例: -100万 → -50万 は改善だが比率計算では -50% と出て誤読される)。
  /// そうした場合は null を返し、UI 側は「—」を出して ±¥ のみで判断させる。
  final double? deltaPercent;

  /// スパークライン用の系列 (monthKey 昇順 / 最大 [AssetNetWorthPanelService.sparklineMonths] 件)。
  final List<AssetNetWorthPoint> sparkline;

  /// 2026年1〜12月の月次推移 (総資産・負債・純資産)。欠損月は null。
  final List<AssetMonthlyTrendPoint> year2026Trend;

  const AssetNetWorthPanel({
    required this.netWorth,
    required this.positiveAssetTotal,
    required this.liabilityTotal,
    required this.monthKey,
    required this.previousNetWorth,
    required this.deltaAmount,
    required this.deltaPercent,
    required this.sparkline,
    this.year2026Trend = const <AssetMonthlyTrendPoint>[],
  });

  static const AssetNetWorthPanel empty = AssetNetWorthPanel(
    netWorth: null,
    positiveAssetTotal: null,
    liabilityTotal: null,
    monthKey: null,
    previousNetWorth: null,
    deltaAmount: null,
    deltaPercent: null,
    sparkline: <AssetNetWorthPoint>[],
  );

  bool get hasData => netWorth != null;

  bool get hasDelta => deltaAmount != null;

  bool get hasDeltaPercent => deltaPercent != null;

  /// 前月比がプラス (据え置き含む)。delta が無い場合は false。
  bool get isImproved => (deltaAmount ?? 0) >= 0 && hasDelta;

  /// スパークラインを描画するに足る点数があるか。
  bool get hasSparkline => sparkline.length >= 2;

  int get year2026DataMonths =>
      year2026Trend.where((p) => p.hasData).length;

  bool get hasYear2026Trend => year2026DataMonths > 0;
}

/// 月次スナップショットから純資産パネルを組み立てる純サービス。
///
/// 金額・変化率はすべてローカルで deterministic に算出し、AI は関与しない
/// (issue 注意事項準拠)。
class AssetNetWorthPanelService {
  const AssetNetWorthPanelService();

  /// スパークラインに用いる直近月数。
  static const int sparklineMonths = 6;

  /// [snapshots] (順不同可) から最新月を基準にパネルを構築する。
  ///
  /// [currentMonthSnapshot] を渡すと同一 monthKey の履歴より優先する
  /// (ライブの当月を未保存でも反映するため)。
  AssetNetWorthPanel build({
    required List<AssetLiabilityMonthlySnapshot> snapshots,
    AssetLiabilityMonthlySnapshot? currentMonthSnapshot,
  }) {
    final byMonth = <String, AssetLiabilityMonthlySnapshot>{};
    for (final s in snapshots) {
      final key = s.monthKey.trim();
      if (key.isEmpty) continue;
      byMonth[key] = s;
    }
    if (currentMonthSnapshot != null) {
      final key = currentMonthSnapshot.monthKey.trim();
      if (key.isNotEmpty) byMonth[key] = currentMonthSnapshot;
    }
    if (byMonth.isEmpty) {
      return AssetNetWorthPanel.empty;
    }

    final keys = byMonth.keys.toList()..sort();
    final latest = byMonth[keys.last]!;
    // 保存履歴の直前ではなく、暦上の前月だけを比較する。
    // 欠月を飛び越えた差額を「前月比」と表示しない。
    final latestMonth = DateTime.tryParse('${keys.last}-01');
    final previousMonth = latestMonth == null
        ? null
        : DateTime(latestMonth.year, latestMonth.month - 1);
    final previousKey = previousMonth == null
        ? null
        : '${previousMonth.year.toString().padLeft(4, '0')}-'
            '${previousMonth.month.toString().padLeft(2, '0')}';
    final previous = previousKey == null ? null : byMonth[previousKey];

    final delta = previous == null ? null : latest.netWorth - previous.netWorth;
    // 前月が正のときだけ変化率を出す (0 除算 / 負の基準での符号反転を回避)。
    final percent = (previous != null && previous.netWorth > 0 && delta != null)
        ? delta / previous.netWorth * 100
        : null;

    final tail = keys.length <= sparklineMonths
        ? keys
        : keys.sublist(keys.length - sparklineMonths);

    return AssetNetWorthPanel(
      netWorth: latest.netWorth,
      positiveAssetTotal: latest.positiveAssetTotal,
      liabilityTotal: latest.liabilityTotal,
      monthKey: latest.monthKey,
      previousNetWorth: previous?.netWorth,
      deltaAmount: delta,
      deltaPercent: percent,
      sparkline: [
        for (final k in tail)
          AssetNetWorthPoint(monthKey: k, netWorth: byMonth[k]!.netWorth),
      ],
      year2026Trend: [
        for (var m = 1; m <= 12; m++)
          _trendPoint(m, byMonth['2026-${m.toString().padLeft(2, '0')}']),
      ],
    );
  }

  static AssetMonthlyTrendPoint _trendPoint(
    int month,
    AssetLiabilityMonthlySnapshot? snapshot,
  ) {
    if (snapshot == null) return AssetMonthlyTrendPoint(month: month);
    return AssetMonthlyTrendPoint(
      month: month,
      positiveAssetTotal: snapshot.positiveAssetTotal,
      liabilityTotal: snapshot.liabilityTotal,
      netWorth: snapshot.netWorth,
    );
  }
}
