/// 資産管理ページが直接保持する安全系スカラ・ID 集合 (最低安全残高 /
/// 生活防衛費エンベロープ / 返済停止口座 / 一括返済リクエスト済み口座) の
/// `asset_pref_mirror` 往復ヘルパー (#7027)。
///
/// これらの値は従来ページ内 SharedPreferences キーにのみ保存されていた
/// (端末ローカルのみ)。#6850 の方針に従い、ローカル保存形・既定値・
/// クランプはページ側の既存規約を変えず、ミラー用の encode / decode と
/// 和集合マージだけをここへ切り出す。スカラは給料額ストアと同じ
/// `{amount: N}` 形、ID 集合はトゥームストーンと同じ `{ids: [...]}` 形。
class AssetSafetySettingsMirror {
  const AssetSafetySettingsMirror._();

  /// 金額スカラを `asset_pref_mirror.value` (jsonb) 形へ変換する。
  static Map<String, dynamic> encodeAmountMirrorValue(double amount) {
    return <String, dynamic>{'amount': amount};
  }

  /// `asset_pref_mirror.value` (jsonb) から金額スカラを復元する。
  /// 不正値・未設定は null。クランプは呼び出し側の既存規約で行う。
  static double? decodeAmountMirrorValue(dynamic value) {
    if (value is Map && value['amount'] is num) {
      final amount = (value['amount'] as num).toDouble();
      return amount.isFinite ? amount : null;
    }
    return null;
  }

  /// ON/OFF スカラを `asset_pref_mirror.value` (jsonb) 形へ変換する。
  static Map<String, dynamic> encodeEnabledMirrorValue(bool enabled) {
    return <String, dynamic>{'enabled': enabled};
  }

  /// `asset_pref_mirror.value` (jsonb) から ON/OFF スカラを復元する。
  /// 不正値・未設定は null。
  static bool? decodeEnabledMirrorValue(dynamic value) {
    if (value is Map && value['enabled'] is bool) {
      return value['enabled'] as bool;
    }
    return null;
  }

  /// 口座 ID 集合を `asset_pref_mirror.value` (jsonb) 形へ変換する
  /// (`{ids: [...]}` / 決定的な並びのためソートする)。
  static Map<String, dynamic> encodeIdsMirrorValue(Set<String> ids) {
    final sorted = ids.where((id) => id.isNotEmpty).toList()..sort();
    return <String, dynamic>{'ids': sorted};
  }

  /// `asset_pref_mirror.value` (jsonb) から口座 ID 集合を復元する。
  /// 形が不正なら空集合。
  static Set<String> decodeIdsMirrorValue(dynamic value) {
    if (value is! Map) {
      return <String>{};
    }
    final rawIds = value['ids'];
    if (rawIds is! List) {
      return <String>{};
    }
    return <String>{
      for (final id in rawIds)
        if ((id?.toString() ?? '').isNotEmpty) id.toString(),
    };
  }

  /// 端末間マージ: ID の和集合を取る。返済停止・一括依頼は UI 上
  /// 追加のみ (解除導線なし) のため、和集合マージで削除伝播は不要
  /// (残高履歴の mergeRemote と同じ非破壊規約 / #6850)。
  static Set<String> mergeIds({
    required Set<String> local,
    required Set<String> remote,
  }) {
    return <String>{...remote, ...local};
  }
}
