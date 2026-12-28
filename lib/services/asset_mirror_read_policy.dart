/// 集約 pref ミラー (`asset_pref_mirror`) の読み取りポリシー。
///
/// 既定 (フラグ ON) は Supabase 正本化 Phase B。比較可能な更新時刻で LWW 判定し、
/// 更新時刻のない既存ローカル値は移行時の上書きから保護する
/// (詳細は docs/LOCAL_PERSISTENCE_RETIREMENT_ROADMAP.md)。
///
/// `--dart-define=ASSET_MIRROR_READS_AUTHORITATIVE=false` で従来の
/// 「ローカル優先・ミラーはローカルが空のときだけ復元」へ戻せる。
class AssetMirrorReadPolicy {
  const AssetMirrorReadPolicy._();

  static const String flagName = 'ASSET_MIRROR_READS_AUTHORITATIVE';

  /// ビルド時フラグ。既定 true。明示的な false でロールバックする。
  static const bool authoritative = bool.fromEnvironment(
    flagName,
    defaultValue: true,
  );

  /// Phase 3: legacy per-key 行の読みフォールバックを撤去するビルド時フラグ。
  ///
  /// 既定 false (= legacy 行も読む現行挙動 / プロダクション無変更)。true で
  /// `asset_pref_mirror` の読みを集約行のみに絞る。本番有効化は dart-define で行い、
  /// 既定 false なので削除するだけで即時ロールバックできる。
  ///
  /// **有効化の前提**: docs/PHASE3_LEGACY_ZERO_DRYRUN.md の dry-run が全 PASS
  /// (legacy 残存ゼロ + 旧クライアント不在) を確認できた後にのみ true にする。
  static const String legacyReadDisabledFlag =
      'ASSET_LEGACY_PREF_READ_DISABLED';

  static const bool legacyReadDisabled = bool.fromEnvironment(
    legacyReadDisabledFlag,
    defaultValue: false,
  );

  /// `asset_pref_mirror` 読みの `inFilter('pref_key', ...)` に渡すキー一覧を返す
  /// 純関数。[legacyReadDisabled] が true なら集約キーのみ(legacy フォールバック
  /// 撤去)、false なら集約 + legacy キー(現行)。
  ///
  /// [legacyDisabled] はテスト用の上書き。省略時はビルド時フラグを使う。
  static List<String> readPrefKeys({
    required String aggregatedKey,
    required List<String> legacyKeys,
    bool? legacyDisabled,
  }) {
    final disabled = legacyDisabled ?? legacyReadDisabled;
    if (disabled) {
      return <String>[aggregatedKey];
    }
    return <String>[aggregatedKey, ...legacyKeys];
  }
}

/// LWW 解決の結果: サーバ行を採用するか、ローカルを維持するか。
enum AssetMirrorAdoption { adoptMirror, keepLocal }

/// Map ドメインを入力の変更なしで union マージする。
/// dirty・tombstone キーはミラーから復元せず、既存ローカル値を保持する。
/// [adoptConflicts] は衝突キーごとに更新時刻を比較して採否を返す。
({Map<K, V> merged, Set<K> adoptedKeys}) mergeMirrorMap<K, V>({
  required Map<K, V> local,
  required Map<K, V> mirror,
  required Set<K> dirtyKeys,
  required Set<K> tombstonedKeys,
  required bool Function(K key) adoptConflicts,
}) {
  final merged = Map<K, V>.of(local);
  final adoptedKeys = <K>{};
  for (final entry in mirror.entries) {
    final key = entry.key;
    if (dirtyKeys.contains(key) || tombstonedKeys.contains(key)) {
      continue;
    }
    if (!local.containsKey(key) || adoptConflicts(key)) {
      merged[key] = entry.value;
      adoptedKeys.add(key);
    }
  }
  return (merged: merged, adoptedKeys: adoptedKeys);
}

/// 集約 pref ミラーの採否を last-write-wins で判定する純関数。
///
/// - ミラー無し → ローカル維持。
/// - ローカル無し → ミラー採用。
/// - 両方あり → `updated_at` が新しい方を採用 (同時刻はローカル維持で安定)。
///   - ローカルの timestamp が null (= タイムスタンプ導入前の legacy ローカル) の場合は
///     新旧を判定できないため、既存ローカル値を維持する。
///   - ミラーの timestamp が null (想定外) の場合は安全側でローカル維持。
AssetMirrorAdoption resolveMirrorRead({
  required bool hasLocal,
  required bool hasMirror,
  required DateTime? localUpdatedAt,
  required DateTime? mirrorUpdatedAt,
}) {
  if (!hasMirror) {
    return AssetMirrorAdoption.keepLocal;
  }
  if (!hasLocal) {
    return AssetMirrorAdoption.adoptMirror;
  }
  if (localUpdatedAt == null) {
    return AssetMirrorAdoption.keepLocal;
  }
  if (mirrorUpdatedAt == null) {
    return AssetMirrorAdoption.keepLocal;
  }
  return mirrorUpdatedAt.isAfter(localUpdatedAt)
      ? AssetMirrorAdoption.adoptMirror
      : AssetMirrorAdoption.keepLocal;
}
