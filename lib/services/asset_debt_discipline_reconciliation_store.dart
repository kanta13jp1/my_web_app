import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 月ごとに「追加借入なし（取引明細で照合済み）」として記録された口座 ID を永続化する。
///
/// 残高差分からの推定が誤検知だった（実借入はなかった）と確認した口座を当月のみ
/// 候補一覧から除外し、翌月以降は再び新しい差分を監視できるようにする。
class AssetDebtDisciplineReconciliationStore {
  static const String prefsKey = 'asset_debt_discipline_reconciled_v1';

  const AssetDebtDisciplineReconciliationStore();

  Future<Map<String, Set<String>>> loadAll({SharedPreferences? prefs}) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final raw = store.getString(prefsKey);
    if (raw == null || raw.isEmpty) {
      return <String, Set<String>>{};
    }
    try {
      return decodeMirrorValue(jsonDecode(raw));
    } catch (_) {
      return <String, Set<String>>{};
    }
  }

  Future<void> saveAll(
    Map<String, Set<String>> byMonth, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final encoded = encodeMirrorValue(byMonth);
    if (encoded.isEmpty) {
      await store.remove(prefsKey);
      return;
    }
    await store.setString(prefsKey, jsonEncode(encoded));
  }

  static Map<String, dynamic> encodeMirrorValue(
    Map<String, Set<String>> byMonth,
  ) {
    final result = <String, dynamic>{};
    for (final entry in byMonth.entries) {
      final monthKey = entry.key.trim();
      if (monthKey.isEmpty) {
        continue;
      }
      final ids = entry.value
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
      if (ids.isNotEmpty) {
        result[monthKey] = ids;
      }
    }
    return result;
  }

  /// 不正なキー・値は捨て、正常な月次照合済み口座 ID のみを復元する。
  static Map<String, Set<String>> decodeMirrorValue(dynamic value) {
    final result = <String, Set<String>>{};
    if (value is! Map) {
      return result;
    }
    value.forEach((dynamic key, dynamic raw) {
      if (key is! String || key.trim().isEmpty || raw is! List) {
        return;
      }
      final ids = raw
          .whereType<String>()
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toSet();
      if (ids.isNotEmpty) {
        result[key.trim()] = ids;
      }
    });
    return result;
  }
}
