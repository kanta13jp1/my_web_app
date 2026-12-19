/// 生活系柱の実施記録 (`pillar_daily_records`) のモデルと集計ロジック。
///
/// 状態は3値で扱う: [PillarRecordStatus.done] (実施の報告あり) /
/// [PillarRecordStatus.notDone] (未達の報告あり) / `null` (未報告)。
/// 未報告を未実施と混同しないことがこの機能の前提であり、派生値
/// (柱ステータス・禁煙の連続日数) は報告があった日のみから計算する。
library;

/// 1 チェックイン項目の状態。行が無い、または status が NULL の場合は
/// 「未報告」であり、この enum には含めない (呼び出し側で `null` を使う)。
enum PillarRecordStatus {
  done,
  notDone;

  /// DB の text 値へ変換する。
  String get dbValue => switch (this) {
        PillarRecordStatus.done => 'done',
        PillarRecordStatus.notDone => 'not_done',
      };

  /// DB の text 値から変換する。不明な値は未報告 (`null`) として扱う。
  static PillarRecordStatus? fromDbValue(Object? value) => switch (value) {
        'done' => PillarRecordStatus.done,
        'not_done' => PillarRecordStatus.notDone,
        _ => null,
      };
}

/// チェックイン項目の定義。
class PillarRecordItemDef {
  const PillarRecordItemDef({
    required this.key,
    required this.label,
    required this.pillarNo,
    this.description = '',
  });

  /// `pillar_daily_records.item_key`。
  final String key;

  /// 表示名。
  final String label;

  /// 主対応の柱番号。横断項目 (時間の使い道) は `null`。
  final int? pillarNo;

  /// 補足説明。
  final String description;
}

/// 21:30 チェックインの項目 + 第67柱 (睡眠・体調・運動)。
///
/// 第67柱は従来チェックインに対応項目が無く常に未実施に見えていたため、
/// 実施/未実施 + 一言メモだけの軽い項目として追加した。
const List<PillarRecordItemDef> kPillarRecordItems = <PillarRecordItemDef>[
  PillarRecordItemDef(
    key: 'floor_zero',
    label: '床に物を置かない (Floor Zero)',
    pillarNo: 99,
  ),
  PillarRecordItemDef(key: 'unknown_bag', label: '不明袋は当日中に捨てる', pillarNo: 99),
  PillarRecordItemDef(key: 'housework', label: '家事・日常タスク', pillarNo: 19),
  PillarRecordItemDef(
    key: 'no_smoking',
    label: '禁煙',
    pillarNo: 28,
    description: '吸わなかった報告があった日だけ連続日数に数える',
  ),
  PillarRecordItemDef(
    key: 'debt',
    label: '借金返済',
    pillarNo: 29,
    description: '新規借入・リボ増ゼロの確認。返済は明細ベースの金額のみ',
  ),
  PillarRecordItemDef(key: 'spending', label: '支出最適化', pillarNo: 36),
  PillarRecordItemDef(
    key: 'guitar',
    label: 'ギター練習',
    pillarNo: 37,
    description: '全曲1回ずつ + 最後の1曲を10回繰り返し、10回目を撮影',
  ),
  PillarRecordItemDef(key: 'sleep_health', label: '睡眠・体調・運動', pillarNo: 67),
  PillarRecordItemDef(
    key: 'time_use',
    label: '時間の使い道',
    pillarNo: null,
    description: '投資 / 維持 / 浪費に分類する横断記録。柱の実施判定には使わない',
  ),
];

/// 生活系8柱の番号。
const List<int> kLifePillarNumbers = <int>[19, 28, 29, 36, 37, 67, 99, 100];

/// 柱番号 -> 柱の名称 (PILLAR_MASTER の表記)。
const Map<int, String> kLifePillarLabels = <int, String>{
  19: '家事・日常タスク',
  28: '禁煙継続＆公開',
  29: '借金返済＆完済物語',
  36: '支出最適化・固定費削減',
  37: 'ギター練習・音楽クリエイティブ',
  67: '睡眠・体調・運動',
  99: '断捨離・床置きゼロ・不明袋当日処分',
  100: '掃除・片づけ・生活衛生＆定位置リセット',
};

/// 柱番号 -> その柱の実施判定に使う項目キー。
///
/// 副対応もここで展開する: floor_zero と housework は第100柱の判定にも使う。
const Map<int, List<String>> kPillarItemKeys = <int, List<String>>{
  19: <String>['housework'],
  28: <String>['no_smoking'],
  29: <String>['debt'],
  36: <String>['spending'],
  37: <String>['guitar'],
  67: <String>['sleep_health'],
  99: <String>['floor_zero', 'unknown_bag'],
  100: <String>['floor_zero', 'housework'],
};

/// `pillar_daily_records` の1行。
class PillarDailyRecord {
  const PillarDailyRecord({
    required this.recordDate,
    required this.itemKey,
    this.pillarNo,
    this.status,
    this.detail = const <String, dynamic>{},
    this.note,
    this.source = 'claude_checkin',
    this.reportedAt,
    this.updatedAt,
  });

  /// 対象日 (時刻なし)。
  final DateTime recordDate;

  final String itemKey;

  final int? pillarNo;

  /// `null` は未報告。
  final PillarRecordStatus? status;

  final Map<String, dynamic> detail;

  final String? note;

  final String source;

  final DateTime? reportedAt;

  final DateTime? updatedAt;

  factory PillarDailyRecord.fromRow(Map<String, dynamic> row) {
    final rawDate = row['record_date']?.toString() ?? '';
    final parsedDate = DateTime.tryParse(rawDate);
    final rawDetail = row['detail'];
    return PillarDailyRecord(
      recordDate: parsedDate == null
          ? DateTime(1970)
          : DateTime(parsedDate.year, parsedDate.month, parsedDate.day),
      itemKey: row['item_key']?.toString() ?? '',
      pillarNo: _parseInt(row['pillar_no']),
      status: PillarRecordStatus.fromDbValue(row['status']),
      detail: rawDetail is Map
          ? Map<String, dynamic>.from(rawDetail)
          : const <String, dynamic>{},
      note: row['note']?.toString(),
      source: row['source']?.toString() ?? 'claude_checkin',
      reportedAt: DateTime.tryParse(row['reported_at']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(row['updated_at']?.toString() ?? ''),
    );
  }

  static int? _parseInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }
}

/// 日付を `yyyy-MM-dd` に整形する (DB の date 型との受け渡し用)。
String pillarRecordDateKey(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// 時刻を落として日付だけにする。
DateTime pillarRecordDay(DateTime date) =>
    DateTime(date.year, date.month, date.day);

/// 柱のステータスを、その日の項目別ステータスから決める。
///
/// SQL ビュー `pillar_status_daily` と同じ規則:
/// 対応項目に done が1つでもあれば done、done がなく not_done の報告が
/// あれば not_done、報告が1件もなければ `null` (未報告)。
PillarRecordStatus? pillarStatusFor({
  required int pillarNo,
  required Map<String, PillarRecordStatus?> statusByItemKey,
}) {
  final keys = kPillarItemKeys[pillarNo] ?? const <String>[];
  var hasNotDone = false;
  for (final key in keys) {
    final status = statusByItemKey[key];
    if (status == PillarRecordStatus.done) {
      return PillarRecordStatus.done;
    }
    if (status == PillarRecordStatus.notDone) {
      hasNotDone = true;
    }
  }
  return hasNotDone ? PillarRecordStatus.notDone : null;
}

/// 禁煙の連続日数の計算結果。
class SmokingStreak {
  const SmokingStreak({required this.days, this.lastReportedDate});

  /// 確定した連続日数 (最終報告日を含む)。
  final int days;

  /// 直近で報告があった日。報告が一度も無ければ `null`。
  final DateTime? lastReportedDate;
}

/// 禁煙の連続日数を、報告があった日のみから計算する。
///
/// [statusByDate] は日付キー (`yyyy-MM-dd`) -> ステータス (`null` は未報告)。
/// 未報告の日は「吸った」扱いにも「吸わなかった」扱いにもせず、連続を
/// そこで切る。最終報告日が not_done なら 0 日。
SmokingStreak computeSmokingStreak({
  required Map<String, PillarRecordStatus?> statusByDate,
  required DateTime today,
}) {
  var cursor = pillarRecordDay(today);
  // まず最終報告日まで遡る。未報告の日 (行が無い、または status が null) は
  // 起点にならない。連続の計算自体は最終報告日から過去へ数える。
  DateTime? lastReported;
  for (var i = 0; i < 3660; i++) {
    final key = pillarRecordDateKey(cursor);
    if (statusByDate.containsKey(key) && statusByDate[key] != null) {
      lastReported = cursor;
      break;
    }
    cursor = cursor.subtract(const Duration(days: 1));
  }
  if (lastReported == null) {
    return const SmokingStreak(days: 0);
  }
  if (statusByDate[pillarRecordDateKey(lastReported)] !=
      PillarRecordStatus.done) {
    return SmokingStreak(days: 0, lastReportedDate: lastReported);
  }
  var days = 0;
  var day = lastReported;
  while (statusByDate[pillarRecordDateKey(day)] == PillarRecordStatus.done) {
    days += 1;
    day = day.subtract(const Duration(days: 1));
  }
  return SmokingStreak(days: days, lastReportedDate: lastReported);
}

/// 期間内の柱別集計 (ページの「柱別の状況」表示用)。
class PillarPeriodSummary {
  const PillarPeriodSummary({
    required this.pillarNo,
    required this.doneDays,
    required this.notDoneDays,
    required this.unreportedDays,
  });

  final int pillarNo;
  final int doneDays;
  final int notDoneDays;

  /// 未報告の日数。実施日数とは別に数える。
  final int unreportedDays;
}

/// [records] から直近 [days] 日分 (今日を含む) の柱別集計を作る。
List<PillarPeriodSummary> summarizePillars({
  required List<PillarDailyRecord> records,
  required DateTime today,
  required int days,
}) {
  final end = pillarRecordDay(today);
  final start = end.subtract(Duration(days: days - 1));
  final byDate = <String, Map<String, PillarRecordStatus?>>{};
  for (final record in records) {
    final day = pillarRecordDay(record.recordDate);
    if (day.isBefore(start) || day.isAfter(end)) continue;
    byDate.putIfAbsent(
      pillarRecordDateKey(day),
      () => <String, PillarRecordStatus?>{},
    )[record.itemKey] = record.status;
  }
  return <PillarPeriodSummary>[
    for (final pillarNo in kLifePillarNumbers)
      _summarizeOne(
        pillarNo: pillarNo,
        byDate: byDate,
        start: start,
        days: days,
      ),
  ];
}

PillarPeriodSummary _summarizeOne({
  required int pillarNo,
  required Map<String, Map<String, PillarRecordStatus?>> byDate,
  required DateTime start,
  required int days,
}) {
  var done = 0;
  var notDone = 0;
  var unreported = 0;
  for (var i = 0; i < days; i++) {
    final day = start.add(Duration(days: i));
    final status = pillarStatusFor(
      pillarNo: pillarNo,
      statusByItemKey: byDate[pillarRecordDateKey(day)] ??
          const <String, PillarRecordStatus?>{},
    );
    switch (status) {
      case PillarRecordStatus.done:
        done += 1;
      case PillarRecordStatus.notDone:
        notDone += 1;
      case null:
        unreported += 1;
    }
  }
  return PillarPeriodSummary(
    pillarNo: pillarNo,
    doneDays: done,
    notDoneDays: notDone,
    unreportedDays: unreported,
  );
}
