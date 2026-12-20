import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/meal_record.dart';

/// 食事の写真記録 (`meal_records`) のデータ供給。
///
/// RLS で本人の行だけが読み書きできる前提。ログイン済みでなければ何もしない。
/// 写真は Storage バケット [photoBucket] (非公開) に置き、表示は署名付き
/// URL で行う。栄養素ベースの既存ログ (lifestyle-hub EF) とは別系統。
class MealRecordsService {
  MealRecordsService({SupabaseClient? client}) : _injected = client;

  // テストで差し替えられるよう、Supabase.instance は遅延解決する。
  final SupabaseClient? _injected;

  SupabaseClient get _client => _injected ?? Supabase.instance.client;

  /// 記録テーブル名。
  static const String tableName = 'meal_records';

  /// 写真バケット名 (非公開)。
  static const String photoBucket = 'meal-photos';

  /// 署名付き URL の有効期限 (秒)。
  static const int signedUrlExpirySeconds = 3600;

  /// 写真の最大サイズ (バケット側の file_size_limit と一致)。
  static const int maxPhotoBytes = 5 * 1024 * 1024;

  /// ログイン済みか。
  bool get isSignedIn => _client.auth.currentSession != null;

  String get _userId => _client.auth.currentUser?.id ?? '';

  /// 最近の記録を日時の新しい順に取得する。
  Future<List<MealRecord>> fetchRecords({int limit = 100}) async {
    final data = await _client
        .from(tableName)
        .select(
          'id,eaten_at,meal_type,title,memo,photo_path,created_at,updated_at',
        )
        .eq('user_id', _userId)
        .order('eaten_at', ascending: false)
        .limit(limit);
    return data.map(MealRecord.fromRow).toList();
  }

  /// 写真をアップロードし、そのパスを返す。
  Future<String> uploadPhoto({
    required String recordId,
    required Uint8List bytes,
    required String fileName,
  }) async {
    if (bytes.isEmpty) {
      throw ArgumentError.value(bytes.length, 'bytes', 'must not be empty');
    }
    if (bytes.length > maxPhotoBytes) {
      throw ArgumentError.value(
        bytes.length,
        'bytes',
        'photo must be <= $maxPhotoBytes bytes',
      );
    }
    final path = buildMealPhotoPath(
      userId: _userId,
      recordId: recordId,
      fileName: fileName,
    );
    await _client.storage.from(photoBucket).uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: mealPhotoContentType(mealPhotoExtension(fileName)),
            upsert: true,
          ),
        );
    return path;
  }

  /// 写真の署名付き URL を返す (表示用)。
  Future<String> signedPhotoUrl(String photoPath) {
    return _client.storage
        .from(photoBucket)
        .createSignedUrl(photoPath, signedUrlExpirySeconds);
  }

  /// 記録を新規作成する。写真がある場合は先にアップロードし、
  /// テーブルへの挿入に失敗したら写真を取り除く (孤児を残さない)。
  Future<MealRecord> createRecord({
    required DateTime eatenAt,
    required MealType mealType,
    String title = '',
    String? memo,
    Uint8List? photoBytes,
    String? photoFileName,
  }) async {
    final id = const Uuid().v4();
    String? photoPath;
    if (photoBytes != null && photoFileName != null) {
      photoPath = await uploadPhoto(
        recordId: id,
        bytes: photoBytes,
        fileName: photoFileName,
      );
    }
    final draft = MealRecord(
      id: id,
      eatenAt: eatenAt,
      mealType: mealType,
      title: title,
      memo: memo,
      photoPath: photoPath,
    );
    try {
      final row = await _client
          .from(tableName)
          .insert(<String, dynamic>{'user_id': _userId, ...draft.toRow()})
          .select()
          .single();
      return MealRecord.fromRow(row);
    } catch (_) {
      if (photoPath != null) {
        await _removePhotoQuietly(photoPath);
      }
      rethrow;
    }
  }

  /// 記録を更新する。
  ///
  /// [newPhotoBytes] がある場合は写真を差し替え、[removePhoto] が
  /// true の場合は写真を外す。どちらでもない場合は写真を維持する。
  Future<MealRecord> updateRecord({
    required MealRecord record,
    required DateTime eatenAt,
    required MealType mealType,
    required String title,
    String? memo,
    Uint8List? newPhotoBytes,
    String? newPhotoFileName,
    bool removePhoto = false,
  }) async {
    var photoPath = record.photoPath;
    String? replacedPath;
    if (newPhotoBytes != null && newPhotoFileName != null) {
      replacedPath = photoPath;
      photoPath = await uploadPhoto(
        recordId: record.id,
        bytes: newPhotoBytes,
        fileName: newPhotoFileName,
      );
    } else if (removePhoto) {
      replacedPath = photoPath;
      photoPath = null;
    }
    final updated = MealRecord(
      id: record.id,
      eatenAt: eatenAt,
      mealType: mealType,
      title: title,
      memo: memo,
      photoPath: photoPath,
    );
    final row = await _client
        .from(tableName)
        .update(updated.toRow()..remove('id'))
        .eq('user_id', _userId)
        .eq('id', record.id)
        .select()
        .single();
    // 差し替え・取り外しで不要になった写真は、更新が成功してから消す。
    if (replacedPath != null && replacedPath != photoPath) {
      await _removePhotoQuietly(replacedPath);
    }
    return MealRecord.fromRow(row);
  }

  /// 記録を削除する。写真も一緒に消す (失敗しても行の削除は完了とする)。
  Future<void> deleteRecord(MealRecord record) async {
    await _client
        .from(tableName)
        .delete()
        .eq('user_id', _userId)
        .eq('id', record.id);
    final path = record.photoPath;
    if (path != null && path.isNotEmpty) {
      await _removePhotoQuietly(path);
    }
  }

  Future<void> _removePhotoQuietly(String path) async {
    try {
      await _client.storage.from(photoBucket).remove(<String>[path]);
    } catch (_) {
      // 写真の削除失敗で記録側の操作を巻き戻さない。
    }
  }
}
