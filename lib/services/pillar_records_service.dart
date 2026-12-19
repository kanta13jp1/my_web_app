import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/pillar_records_models.dart';

/// 生活系柱の実施記録 (`pillar_daily_records`) のデータ供給。
///
/// RLS で本人の行だけが読み書きできる前提。ログイン済みでなければ何もしない。
/// ページからの手入力・訂正は `source = 'app'` で記録し、21:30 チェックイン
/// 経由の記録 (`claude_checkin`) と区別する。
class PillarRecordsService {
  PillarRecordsService({SupabaseClient? client}) : _injected = client;

  // テストでサブクラスが差し替えられるよう、Supabase.instance は遅延解決する。
  final SupabaseClient? _injected;

  SupabaseClient get _client => _injected ?? Supabase.instance.client;

  /// ログイン済みか。
  bool get isSignedIn => _client.auth.currentSession != null;

  String get _userId => _client.auth.currentUser?.id ?? '';

  /// 期間内の記録を日付の新しい順に取得する。
  Future<List<PillarDailyRecord>> fetchRecords({
    required DateTime from,
    required DateTime to,
  }) async {
    final data = await _client
        .from('pillar_daily_records')
        .select(
          'record_date,item_key,pillar_no,status,detail,note,source,'
          'reported_at,updated_at',
        )
        .eq('user_id', _userId)
        .gte('record_date', pillarRecordDateKey(from))
        .lte('record_date', pillarRecordDateKey(to))
        .order('record_date', ascending: false)
        .limit(1000);
    final rows = data is List ? data : const <dynamic>[];
    return rows
        .whereType<Map<String, dynamic>>()
        .map(PillarDailyRecord.fromRow)
        .toList();
  }

  /// 1項目の状態を記録・訂正する (upsert)。
  ///
  /// 既存行の detail は保持する (ページからの訂正で詳細を消さない)。
  Future<void> upsertRecord({
    required DateTime date,
    required PillarRecordItemDef item,
    required PillarRecordStatus status,
    Map<String, dynamic> detail = const <String, dynamic>{},
    String? note,
  }) async {
    await _client.from('pillar_daily_records').upsert(<String, dynamic>{
      'user_id': _userId,
      'record_date': pillarRecordDateKey(date),
      'item_key': item.key,
      'pillar_no': item.pillarNo,
      'status': status.dbValue,
      'detail': detail,
      'note': note,
      'source': 'app',
      'reported_at': DateTime.now().toIso8601String(),
    }, onConflict: 'user_id,record_date,item_key');
  }

  /// 1項目の記録を取り消し、未報告に戻す。
  Future<void> clearRecord({
    required DateTime date,
    required String itemKey,
  }) async {
    await _client
        .from('pillar_daily_records')
        .delete()
        .eq('user_id', _userId)
        .eq('record_date', pillarRecordDateKey(date))
        .eq('item_key', itemKey);
  }
}
