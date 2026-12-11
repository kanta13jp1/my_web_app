/// 日次の残高記録から「借金全額返済」と「純資産目標」への進捗系列を作る
/// 純粋サービス。UI や Supabase には依存しない。
///
/// 入力は資産管理ページが `cfo_assets` から読み込む日次スナップショット
/// （`yyyy-MM-dd` -> 口座名 -> 符号付き残高）と同形式。正の残高は資産、
/// 負の残高は負債として扱い（AssetLiabilityAccount.isLiability と同じ
/// 符号ルール）、負債は絶対額で合計する。
library;

/// 目標進捗グラフの表示期間。
enum AssetGoalProgressRange {
  /// 全期間（読み込まれた履歴すべて）。
  all(null),

  /// 直近180日。
  days180(180),

  /// 直近90日。
  days90(90),

  /// 直近30日。
  days30(30);

  const AssetGoalProgressRange(this.days);

  /// 対象日数。[all] の場合は null。
  final int? days;
}

/// 1日分の合計値。
class AssetGoalProgressDay {
  const AssetGoalProgressDay({
    required this.date,
    required this.totalAssets,
    required this.totalLiabilities,
  });

  /// 対象日（時刻なし）。
  final DateTime date;

  /// 総資産（正の残高の合計）。
  final double totalAssets;

  /// 総負債（負の残高の絶対額の合計、常に 0 以上）。
  final double totalLiabilities;

  /// 純資産 = 総資産 - 総負債。
  double get netWorth => totalAssets - totalLiabilities;
}

/// 日次進捗系列と目標に対する指標。
class AssetGoalProgress {
  const AssetGoalProgress({
    required this.days,
    required this.recordDates,
    required this.netWorthGoal,
  });

  /// 日次系列（初回記録日から末日まで、欠けた日は前倒し補完済み・昇順）。
  final List<AssetGoalProgressDay> days;

  /// 実際に残高記録がある日の一覧（昇順）。
  final List<DateTime> recordDates;

  /// 純資産の目標額。
  final double netWorthGoal;

  bool get hasData => days.isNotEmpty;

  /// グラフ表示に足る記録があるか。記録日が2日未満では推移にならないため、
  /// その場合は最新値だけを表示し、点を作らない。
  bool get hasEnoughData => recordDates.length >= 2;

  /// 最新日（系列の末日）の値。
  AssetGoalProgressDay? get latest => days.isEmpty ? null : days.last;

  /// 最後に残高が記録された日。
  DateTime? get lastRecordDate => recordDates.isEmpty ? null : recordDates.last;

  /// 目標まであと（純資産が目標を超えていれば 0 以下）。
  double? get remainingToGoal {
    final current = latest;
    return current == null ? null : netWorthGoal - current.netWorth;
  }

  /// 純資産の進捗率（現在純資産 / 目標）。純資産がマイナスなら負の値。
  double? get netWorthProgressRatio {
    final current = latest;
    return current == null ? null : current.netWorth / netWorthGoal;
  }

  /// 総負債の削減率の基準値。
  ///
  /// 系列の初日の総負債を使う。「いつから減らしてきたか」を一貫した
  /// 起点で測るためで、表示期間（[window]）を切り替えても基準は動かない。
  /// なお読み込まれる履歴自体はページ側の取得範囲（直近400日）に
  /// 制限されるため、初日はその範囲の先頭日になる。
  double? get debtBaseline => days.isEmpty ? null : days.first.totalLiabilities;

  /// 総負債の削減率 = (基準 - 現在) / 基準。負債が増えていれば負の値。
  /// 基準が 0 の場合は率が定義できないため null。
  double? get debtReductionRatio {
    final baseline = debtBaseline;
    final current = latest;
    if (baseline == null || current == null || baseline <= 0) {
      return null;
    }
    return (baseline - current.totalLiabilities) / baseline;
  }

  /// 前日比（純資産）。系列が2日未満なら null。
  double? get previousDayNetWorthDelta {
    if (days.length < 2) {
      return null;
    }
    return days.last.netWorth - days[days.length - 2].netWorth;
  }

  /// 表示期間で切り出した系列。基準値などの指標は全体系列基準のまま。
  List<AssetGoalProgressDay> window(AssetGoalProgressRange range) {
    final span = range.days;
    if (span == null || days.isEmpty) {
      return days;
    }
    final lastDay = days.last.date;
    final cutoff =
        DateTime(lastDay.year, lastDay.month, lastDay.day - span + 1);
    return days
        .where((day) => !day.date.isBefore(cutoff))
        .toList(growable: false);
  }
}

/// 日次スナップショットから [AssetGoalProgress] を構築する。
class AssetGoalProgressService {
  const AssetGoalProgressService();

  /// 純資産の目標額（1,000万円）。
  static const double defaultNetWorthGoal = 10000000;

  /// [dailyRecords] は `yyyy-MM-dd` -> 口座名 -> 符号付き残高。
  ///
  /// 系列は初回記録日から [endDate]（省略時は最終記録日）まで毎日1点を
  /// 持つ。各口座の残高は「その日以前の最新記録」で前倒し補完し、
  /// 初回記録より前の日にはその口座を数えない（値を捏造しない）。
  AssetGoalProgress build({
    required Map<String, Map<String, double>> dailyRecords,
    DateTime? endDate,
    double netWorthGoal = defaultNetWorthGoal,
  }) {
    final recordsByDate = <DateTime, Map<String, double>>{};
    for (final entry in dailyRecords.entries) {
      final parsed = DateTime.tryParse(entry.key);
      if (parsed == null) {
        continue;
      }
      final day = DateTime(parsed.year, parsed.month, parsed.day);
      final merged = recordsByDate.putIfAbsent(day, () => <String, double>{});
      entry.value.forEach((title, amount) {
        if (amount.isFinite) {
          merged[title] = amount;
        }
      });
    }
    if (recordsByDate.isEmpty) {
      return AssetGoalProgress(
        days: const <AssetGoalProgressDay>[],
        recordDates: const <DateTime>[],
        netWorthGoal: netWorthGoal,
      );
    }

    final recordDates = recordsByDate.keys.toList()..sort();
    final firstDate = recordDates.first;
    var lastDay = endDate == null
        ? recordDates.last
        : DateTime(endDate.year, endDate.month, endDate.day);
    if (lastDay.isBefore(recordDates.last)) {
      // 最終記録日より前で系列を切ると最新残高が欠落するため丸める。
      lastDay = recordDates.last;
    }

    final titles = <String>{
      for (final snapshot in recordsByDate.values) ...snapshot.keys,
    };
    final accountRecords = <String, List<(DateTime, double)>>{};
    for (final title in titles) {
      final records = <(DateTime, double)>[];
      for (final date in recordDates) {
        final amount = recordsByDate[date]![title];
        if (amount != null) {
          records.add((date, amount));
        }
      }
      accountRecords[title] = records;
    }

    final pointers = <String, int>{for (final title in titles) title: 0};
    final currentBalances = <String, double>{};
    final days = <AssetGoalProgressDay>[];
    for (var day = firstDate;
        !day.isAfter(lastDay);
        day = DateTime(day.year, day.month, day.day + 1)) {
      for (final title in titles) {
        final records = accountRecords[title]!;
        var pointer = pointers[title]!;
        while (pointer < records.length && !records[pointer].$1.isAfter(day)) {
          currentBalances[title] = records[pointer].$2;
          pointer++;
        }
        pointers[title] = pointer;
      }
      var totalAssets = 0.0;
      var totalLiabilities = 0.0;
      for (final balance in currentBalances.values) {
        if (balance > 0) {
          totalAssets += balance;
        } else if (balance < 0) {
          totalLiabilities += balance.abs();
        }
      }
      days.add(
        AssetGoalProgressDay(
          date: day,
          totalAssets: totalAssets,
          totalLiabilities: totalLiabilities,
        ),
      );
    }

    return AssetGoalProgress(
      days: List<AssetGoalProgressDay>.unmodifiable(days),
      recordDates: List<DateTime>.unmodifiable(recordDates),
      netWorthGoal: netWorthGoal,
    );
  }
}
