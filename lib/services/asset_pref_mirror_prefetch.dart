/// `asset_pref_mirror` の行リストを `pref_key` → 行 の Map へ索引する純関数。
///
/// 資産管理ページは起動時に多数の per-key 読み取り
/// (`.from('asset_pref_mirror').select().eq('pref_key', X)`) を個別に発行しており、
/// 端末跨ぎ同期の REST が同時多発して `ERR_INSUFFICIENT_RESOURCES` を誘発していた。
/// 1 回のバッチ取得 (`.eq('user_id', uid)`) で得た全行をこの関数で `pref_key` 索引し、
/// 各ローダーがネットワークを介さずキャッシュから引けるようにする。
///
/// `(user_id, pref_key)` は一意のため 1 キー 1 行。同一キーが複数あれば後勝ち
/// (個別 `.eq('pref_key', X)` が返す `rows.first` 相当の安定性は upsert の一意制約に
/// 依存する前提)。
library;

Map<String, Map<String, dynamic>> indexPrefMirrorRowsByKey(List<dynamic> rows) {
  final map = <String, Map<String, dynamic>>{};
  for (final row in rows) {
    if (row is! Map) {
      continue;
    }
    final key = row['pref_key']?.toString();
    if (key == null || key.isEmpty) {
      continue;
    }
    map[key] = Map<String, dynamic>.from(row);
  }
  return map;
}

/// 起動時の `asset_pref_mirror` 一括取得 (prefetch) の状態。
///
/// [loadedEmpty] (サーバに該当行が0件と確認できた状態) と [failed] (通信・認証
/// エラー等でサーバ状態を確認できなかった状態) を明確に分離し、失敗時に
/// 空サーバ扱いでの backfill や誤った復元完了判定が走らないようにする。
enum AssetPrefMirrorPrefetchStatus {
  loading,
  loggedOut,
  loadedEmpty,
  loaded,
  failed,
}

/// 起動時の `asset_pref_mirror` 取得に失敗したにもかかわらず読み取り結果を参照
/// しようとした場合に送出される例外。空リスト (`[]`) と区別するために用いる。
class AssetPrefMirrorPrefetchFailedException implements Exception {
  const AssetPrefMirrorPrefetchFailedException({
    required this.prefKeys,
    this.cause,
  });

  final List<String> prefKeys;
  final Object? cause;

  @override
  String toString() =>
      'AssetPrefMirrorPrefetchFailedException(prefKeys: $prefKeys, cause: $cause)';
}

/// 起動時 `asset_pref_mirror` 一括取得の結果と状態スナップショット。
class AssetPrefMirrorPrefetchResult {
  const AssetPrefMirrorPrefetchResult({
    required this.status,
    this.rowsByKey = const <String, Map<String, dynamic>>{},
    this.ownerId,
    this.error,
  });

  const AssetPrefMirrorPrefetchResult.loading({String? ownerId})
      : this(status: AssetPrefMirrorPrefetchStatus.loading, ownerId: ownerId);

  const AssetPrefMirrorPrefetchResult.loggedOut()
      : this(status: AssetPrefMirrorPrefetchStatus.loggedOut);

  factory AssetPrefMirrorPrefetchResult.fromRows(
    List<dynamic> rows, {
    required String ownerId,
  }) {
    final indexed = indexPrefMirrorRowsByKey(rows);
    return AssetPrefMirrorPrefetchResult(
      status: indexed.isEmpty
          ? AssetPrefMirrorPrefetchStatus.loadedEmpty
          : AssetPrefMirrorPrefetchStatus.loaded,
      rowsByKey: indexed,
      ownerId: ownerId,
    );
  }

  const AssetPrefMirrorPrefetchResult.failed({
    required String ownerId,
    Object? error,
  }) : this(
          status: AssetPrefMirrorPrefetchStatus.failed,
          ownerId: ownerId,
          error: error,
        );

  final AssetPrefMirrorPrefetchStatus status;
  final Map<String, Map<String, dynamic>> rowsByKey;
  final String? ownerId;
  final Object? error;

  bool get isLoading => status == AssetPrefMirrorPrefetchStatus.loading;

  bool get isVerifiedRemote =>
      status == AssetPrefMirrorPrefetchStatus.loaded ||
      status == AssetPrefMirrorPrefetchStatus.loadedEmpty;

  bool get isConfirmedEmptyServer =>
      status == AssetPrefMirrorPrefetchStatus.loadedEmpty;

  bool get isFailed => status == AssetPrefMirrorPrefetchStatus.failed;

  bool get allowsBackfill => isVerifiedRemote;

  bool get allowsRestoreCompletion =>
      status == AssetPrefMirrorPrefetchStatus.loggedOut || isVerifiedRemote;

  List<Map<String, dynamic>> selectRows(List<String> prefKeys) {
    if (isFailed) {
      throw AssetPrefMirrorPrefetchFailedException(
        prefKeys: List<String>.unmodifiable(prefKeys),
        cause: error,
      );
    }
    return <Map<String, dynamic>>[
      for (final key in prefKeys)
        if (rowsByKey[key] != null) rowsByKey[key]!,
    ];
  }
}
