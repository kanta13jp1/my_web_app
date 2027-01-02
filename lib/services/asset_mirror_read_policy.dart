import 'package:my_web_app/services/asset_pref_mirror_prefetch.dart';

/// 集約 pref ミラー (`asset_pref_mirror`) の読み取りポリシー。
///
/// 既定 (フラグ ON) は Supabase 正本化 Phase B。ただし判定粒度は
/// **ドメイン (pref_key) 単位の LWW + キー単位の dirty 保護** であり、
/// 真の per-key LWW ではない (ミラー行・ローカルともキー別の更新時刻を
/// 保持していないため / 既知の制限 #3415 は未解決)。
/// 更新時刻のない既存ローカル値 (legacy) は移行時の上書きから保護し、
/// その状態のローカル値は起動時復元でサーバへ書き戻さない
/// (詳細は docs/LOCAL_PERSISTENCE_RETIREMENT_ROADMAP.md)。
///
/// `--dart-define=ASSET_MIRROR_READS_AUTHORITATIVE=false` を付けて再ビルド・
/// 再デプロイすると従来の「ローカル優先・ミラーはローカルが空のときだけ復元」へ
/// 戻る (即時ではない。ON 期間中にサーバ値で置き換わったローカル値は戻らない)。
class AssetMirrorReadPolicy {
  const AssetMirrorReadPolicy._();

  static const String flagName = 'ASSET_MIRROR_READS_AUTHORITATIVE';

  /// ビルド時フラグ。既定 true。明示的な false で再ビルドするとロールバックする。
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
///
/// - ミラーにだけあるキーは追加する。
/// - [dirtyKeys]・[tombstonedKeys] に含まれるキーはミラーから追加も上書きもしない。
///   呼び出し側 (資産ページ) は `dirtyKeys.where(local.containsKey)` でローカルに
///   あるキーだけを渡すため、ローカルに無い dirty キー (削除後に未同期など) は
///   tombstone が無ければミラーから復活する (従来挙動の維持)。
/// - 衝突キー (両方にある非 dirty キー) は [adoptConflicts] で採否を決める。
///   関数はキーを受け取るが、現状の呼び出し側はドメイン単位の単一判定を
///   全キーに適用している (キー別の更新時刻を保持していないため / #3415)。
///
/// `keptLocalKeys` は「衝突したがローカル値を維持し、かつ値がミラーと異なる
/// キー」(dirty を含む)。値の一致は [valueEquals] (省略時 `==`) で判定する。
({Map<K, V> merged, Set<K> adoptedKeys, Set<K> keptLocalKeys})
    mergeMirrorMap<K, V>({
  required Map<K, V> local,
  required Map<K, V> mirror,
  required Set<K> dirtyKeys,
  required Set<K> tombstonedKeys,
  required bool Function(K key) adoptConflicts,
  bool Function(V local, V mirror)? valueEquals,
}) {
  final same = valueEquals ?? (V a, V b) => a == b;
  final merged = Map<K, V>.of(local);
  final adoptedKeys = <K>{};
  final keptLocalKeys = <K>{};
  for (final entry in mirror.entries) {
    final key = entry.key;
    if (tombstonedKeys.contains(key)) {
      continue;
    }
    final collides = local.containsKey(key);
    if (dirtyKeys.contains(key)) {
      if (collides && !same(local[key] as V, entry.value)) {
        keptLocalKeys.add(key);
      }
      continue;
    }
    if (!collides || adoptConflicts(key)) {
      merged[key] = entry.value;
      adoptedKeys.add(key);
    } else if (!same(local[key] as V, entry.value)) {
      keptLocalKeys.add(key);
    }
  }
  return (
    merged: merged,
    adoptedKeys: adoptedKeys,
    keptLocalKeys: keptLocalKeys,
  );
}

/// 集約 pref ミラーの採否を last-write-wins で判定する純関数。
///
/// - ミラー無し → ローカル維持。
/// - ローカル無し → ミラー採用。
/// - 両方あり → `updated_at` が新しい方を採用 (同時刻はローカル維持で安定)。
///   - ローカルの timestamp が null (= タイムスタンプ導入前の legacy ローカル) の場合は
///     新旧を判定できないため、既存ローカル値を維持する。
///     ただし [adoptMirrorWhenLocalUntimestamped] が true のドメイン (フラグに
///     関係なく常に LWW で読む定期固定費) は従来どおりミラーを採用する。
///   - ミラーの timestamp が null (想定外) の場合は安全側でローカル維持。
AssetMirrorAdoption resolveMirrorRead({
  required bool hasLocal,
  required bool hasMirror,
  required DateTime? localUpdatedAt,
  required DateTime? mirrorUpdatedAt,
  bool adoptMirrorWhenLocalUntimestamped = false,
}) {
  if (!hasMirror) {
    return AssetMirrorAdoption.keepLocal;
  }
  if (!hasLocal) {
    return AssetMirrorAdoption.adoptMirror;
  }
  if (localUpdatedAt == null) {
    return adoptMirrorWhenLocalUntimestamped
        ? AssetMirrorAdoption.adoptMirror
        : AssetMirrorAdoption.keepLocal;
  }
  if (mirrorUpdatedAt == null) {
    return AssetMirrorAdoption.keepLocal;
  }
  return mirrorUpdatedAt.isAfter(localUpdatedAt)
      ? AssetMirrorAdoption.adoptMirror
      : AssetMirrorAdoption.keepLocal;
}

/// authoritative 読みで「ローカル更新時刻が無いため LWW 判定せずローカル維持」に
/// なったか。true のドメインは更新時刻のないローカル値をサーバへ書き戻さない
/// (古い値がもう一方の端末の新しい値を上書きするのを防ぐ)。
bool isUntimestampedLocalProtected({
  required bool authoritative,
  required bool hasLocal,
  required bool hasMirror,
  required DateTime? localUpdatedAt,
}) {
  return authoritative && hasLocal && hasMirror && localUpdatedAt == null;
}

/// 起動時ミラー復元 1 ドメイン分の結果 (未払い内訳の同期元表示用)。
class AssetMirrorRestoreOutcome {
  const AssetMirrorRestoreOutcome({
    required this.retainsLocal,
    this.untimestampedLocal = false,
  });

  /// サーバ値と比較できた衝突キーのうちローカル値を維持したものがある、
  /// またはサーバ値と比較せずにローカル値を使った (フラグ OFF・復元失敗)。
  final bool retainsLocal;

  /// 更新時刻のない旧ローカル値を保護した (legacy)。
  final bool untimestampedLocal;
}

/// 未払い内訳の同期元ラベル。[status] は起動時 prefetch の状態、[outcomes] は
/// 未払い計算に関わるドメインの表示名 → 復元結果。
///
/// 「設定ミラー取得済み」は起動時の取得結果。月次支払済み状態や金額の一致は保証しない。
String describeUnpaidSyncSource({
  required AssetPrefMirrorPrefetchStatus status,
  required Map<String, AssetMirrorRestoreOutcome> outcomes,
}) {
  switch (status) {
    case AssetPrefMirrorPrefetchStatus.loggedOut:
      return '未ログイン（この端末のローカル値）';
    case AssetPrefMirrorPrefetchStatus.loading:
      return '確認中';
    case AssetPrefMirrorPrefetchStatus.failed:
      return 'ローカル表示中（サーバ未確認）';
    case AssetPrefMirrorPrefetchStatus.loaded:
    case AssetPrefMirrorPrefetchStatus.loadedEmpty:
      final localDomains = [
        for (final entry in outcomes.entries)
          if (entry.value.retainsLocal) entry.key,
      ];
      if (localDomains.isEmpty) {
        return status == AssetPrefMirrorPrefetchStatus.loadedEmpty
            ? 'サーバ設定なし（端末の値を使用）'
            : '設定ミラー取得済み';
      }
      final legacy = outcomes.values.any(
        (outcome) => outcome.retainsLocal && outcome.untimestampedLocal,
      );
      final label = '一部ローカル値（${localDomains.join('・')}）';
      if (!legacy) {
        return label;
      }
      return '$label\n更新時刻のない旧ローカル値を含むためサーバ値と異なる可能性があります';
  }
}
