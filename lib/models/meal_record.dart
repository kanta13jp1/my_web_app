/// 食事の写真記録 (`meal_records`) のモデル。
///
/// 1件 = 日時 ([MealRecord.eatenAt]) / 区分 ([MealType]) / タイトル /
/// メモ / 写真1枚 (任意)。写真の実体は Storage バケット `meal-photos`
/// に置き、ここではパス ([MealRecord.photoPath]) だけを持つ。
///
/// 栄養素ベースの既存ログ (`meal_logs` + lifestyle-hub EF) とは別系統で、
/// こちらは本人の報告そのもの (何を食べたか) を写真付きで残すための記録。
library;

/// 食事の区分。DB の `meal_records.meal_type` と同じ値を使う。
enum MealType {
  breakfast,
  lunch,
  dinner,
  snack;

  /// DB の text 値。
  String get dbValue => name;

  /// 表示名。
  String get label => switch (this) {
        MealType.breakfast => '朝食',
        MealType.lunch => '昼食',
        MealType.dinner => '夕食',
        MealType.snack => '間食',
      };

  /// DB の text 値から変換する。不明な値は間食として扱う (行を落とさない)。
  static MealType fromDbValue(Object? value) => switch (value) {
        'breakfast' => MealType.breakfast,
        'lunch' => MealType.lunch,
        'dinner' => MealType.dinner,
        _ => MealType.snack,
      };
}

/// `meal_records` の1行。
class MealRecord {
  const MealRecord({
    required this.id,
    required this.eatenAt,
    required this.mealType,
    this.title = '',
    this.memo,
    this.photoPath,
    this.createdAt,
    this.updatedAt,
  });

  /// 行 ID (UUID)。
  final String id;

  /// 食べた日時。
  final DateTime eatenAt;

  final MealType mealType;

  /// タイトル (例: トースト)。空でもよい (メモや写真だけの記録も可)。
  final String title;

  final String? memo;

  /// バケット `meal-photos` 内のパス。写真なしは `null`。
  final String? photoPath;

  final DateTime? createdAt;

  final DateTime? updatedAt;

  /// 写真があるか。
  bool get hasPhoto => photoPath != null && photoPath!.isNotEmpty;

  /// 一覧の見出しに使う文字列。タイトル優先、無ければメモ、それも
  /// 無ければ区分名にする (空の見出しを作らない)。
  String get displayTitle {
    if (title.isNotEmpty) return title;
    final m = memo;
    if (m != null && m.isNotEmpty) return m;
    return mealType.label;
  }

  factory MealRecord.fromRow(Map<String, dynamic> row) {
    return MealRecord(
      id: row['id']?.toString() ?? '',
      eatenAt: DateTime.tryParse(row['eaten_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      mealType: MealType.fromDbValue(row['meal_type']),
      title: row['title']?.toString() ?? '',
      memo: row['memo']?.toString(),
      photoPath: row['photo_path']?.toString(),
      createdAt: DateTime.tryParse(row['created_at']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(row['updated_at']?.toString() ?? ''),
    );
  }

  /// 書き込み用の行データ (user_id は呼び出し側が付ける)。
  Map<String, dynamic> toRow() {
    return <String, dynamic>{
      'id': id,
      'eaten_at': eatenAt.toUtc().toIso8601String(),
      'meal_type': mealType.dbValue,
      'title': title,
      'memo': memo,
      'photo_path': photoPath,
    };
  }
}

/// 日付を `yyyy-MM-dd` (端末ローカル) に整形する (一覧のグルーピング用)。
String mealRecordDateKey(DateTime date) {
  final local = date.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// 写真ファイル名から安全な拡張子を取り出す。判定できなければ `jpg`。
String mealPhotoExtension(String fileName) {
  final dot = fileName.lastIndexOf('.');
  if (dot < 0 || dot == fileName.length - 1) return 'jpg';
  final ext = fileName
      .substring(dot + 1)
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
  return switch (ext) {
    'jpg' || 'jpeg' => 'jpg',
    'png' => 'png',
    'webp' => 'webp',
    'gif' => 'gif',
    'heic' => 'heic',
    'heif' => 'heif',
    _ => 'jpg',
  };
}

/// 拡張子から Content-Type を引く。
String mealPhotoContentType(String extension) => switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'heic' => 'image/heic',
      'heif' => 'image/heif',
      _ => 'image/jpeg',
    };

/// Storage 内の写真パスを組み立てる。
///
/// 先頭セグメントを user_id にするのは、バケット `meal-photos` の
/// Storage ポリシー (本人のフォルダだけ読み書き可) と一致させるため。
String buildMealPhotoPath({
  required String userId,
  required String recordId,
  required String fileName,
}) {
  final ext = mealPhotoExtension(fileName);
  return '$userId/$recordId.$ext';
}
