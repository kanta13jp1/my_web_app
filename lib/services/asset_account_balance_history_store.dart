import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 口座（負債）ごとの月末残高を月キー単位で蓄積するローカルストア。
///
/// 既存の月次スナップショット同期（過去に LWW でのデータ消失バグあり）には触れず、
/// 独立した SharedPreferences キーへ自動蓄積する。これにより
/// [AssetDebtTrendAnalyzer] の「前月比で残高が増えたか」判定に必要な
/// 前月末残高を、マイグレーションや edge deploy 無しで供給できる。
///
/// 保存形式: `{ "yyyy-MM": { accountId: balanceMagnitude(正の値) } }`。
class AssetAccountBalanceHistoryStore {
  static const String prefsKey = 'asset_account_balance_history_v1';

  /// 保持する月数の上限（古い月から間引く）。
  static const int maxMonths = 13;

  const AssetAccountBalanceHistoryStore();

  static String formatMonthKey(DateTime month) {
    return '${month.year.toString().padLeft(4, '0')}-'
        '${month.month.toString().padLeft(2, '0')}';
  }

  /// 指定月の口座別残高を保存（同じ月キーは上書き）。
  ///
  /// [balancesByAccountId] は accountId -> 利用残高の絶対額（正の値）。
  Future<void> recordMonth(
    DateTime month,
    Map<String, double> balancesByAccountId, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final history = _decode(store.getString(prefsKey));
    final monthKey = formatMonthKey(month);
    final sanitized = <String, double>{
      for (final entry in balancesByAccountId.entries)
        if (entry.key.trim().isNotEmpty && entry.value.isFinite)
          entry.key.trim(): entry.value.abs(),
    };
    if (sanitized.isEmpty) {
      // 負債が無い月でも「空である」事実を残すと前月比が壊れるため、
      // 空マップでも上書き記録する（負債が消えた=完済の検出にも使える）。
      history[monthKey] = <String, double>{};
    } else {
      history[monthKey] = sanitized;
    }
    _pruneOldMonths(history);
    await store.setString(prefsKey, jsonEncode(history));
  }

  /// 指定月より前で「残高データがある」最も新しい月の口座別残高を返す（無ければ空）。
  ///
  /// 負債ゼロの月は空マップで記録されるため、それを飛ばして実データのある
  /// 直近の月まで遡る。これにより「先月は完済 → 今月新規借入」でも前月比を
  /// 取りこぼさない（空マップを返すと残高増加検出が壊れるのを防ぐ）。
  Future<Map<String, double>> priorMonthBalances(
    DateTime month, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final history = _decode(store.getString(prefsKey));
    final currentKey = formatMonthKey(month);
    final priorKeys = history.keys
        .where((key) => key.compareTo(currentKey) < 0)
        .toList()
      ..sort();
    for (final key in priorKeys.reversed) {
      final balances = history[key]!;
      if (balances.isNotEmpty) {
        return Map<String, double>.unmodifiable(balances);
      }
    }
    return const <String, double>{};
  }

  /// 蓄積済みの全月キー（昇順）。デバッグ・テスト用。
  Future<List<String>> recordedMonthKeys({SharedPreferences? prefs}) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final history = _decode(store.getString(prefsKey));
    return history.keys.toList()..sort();
  }

  /// 蓄積済みの全履歴（monthKey -> {accountId: 残高}）。端末跨ぎミラー同期用。
  Future<Map<String, Map<String, double>>> loadAll({
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    return _decode(store.getString(prefsKey));
  }

  /// 他端末由来のミラー値（jsonb 由来の Map）をローカル履歴へ和集合マージする。
  ///
  /// 月キー・口座とも非破壊（消さない・上書きしない）で、ローカルに無いものだけ
  /// 補完する。競合する口座はローカル値を優先する（各端末は同期済みの残高から
  /// 同値を導くため実害は小さく、月の取りこぼし/巻き戻しを防ぐことを優先）。
  /// 変更があれば true を返す。
  Future<bool> mergeRemote(
    Object? remoteValue, {
    SharedPreferences? prefs,
  }) async {
    final remote = remoteValue is Map
        ? _decodeMap(remoteValue)
        : const <String, Map<String, double>>{};
    if (remote.isEmpty) {
      return false;
    }
    final store = prefs ?? await SharedPreferences.getInstance();
    final local = _decode(store.getString(prefsKey));
    var changed = false;
    remote.forEach((monthKey, remoteBalances) {
      final localBalances = local[monthKey];
      if (localBalances == null) {
        local[monthKey] = Map<String, double>.from(remoteBalances);
        changed = true;
        return;
      }
      remoteBalances.forEach((accountId, balance) {
        if (!localBalances.containsKey(accountId)) {
          localBalances[accountId] = balance;
          changed = true;
        }
      });
    });
    if (changed) {
      _pruneOldMonths(local);
      await store.setString(prefsKey, jsonEncode(local));
    }
    return changed;
  }

  /// ミラーへ全量 upsert するための履歴を返す。
  ///
  /// ミラー行は 1 pref_key への全量 upsert (行置換) のため、部分的な
  /// ローカル履歴をそのまま送るとサーバにしか無い月・口座を消してしまう
  /// (#6850: 履歴ミラーの破壊的 upsert の是正)。送信前にサーバ側の現在値
  /// [remoteValue] を [mergeRemote] でローカルへ和集合マージし、
  /// ローカル ∪ サーバ (競合する口座はローカル優先、[mergeRemote] と
  /// 同じ規約) を送信値として返す。ローカル側もマージ結果へ収束する。
  Future<Map<String, Map<String, double>>> loadAllForMirrorUpload(
    Object? remoteValue, {
    SharedPreferences? prefs,
  }) async {
    await mergeRemote(remoteValue, prefs: prefs);
    return loadAll(prefs: prefs);
  }

  void _pruneOldMonths(Map<String, Map<String, double>> history) {
    if (history.length <= maxMonths) {
      return;
    }
    final keys = history.keys.toList()..sort();
    final removeCount = history.length - maxMonths;
    for (var i = 0; i < removeCount; i++) {
      history.remove(keys[i]);
    }
  }

  Map<String, Map<String, double>> _decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return <String, Map<String, double>>{};
    }
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map
          ? _decodeMap(decoded)
          : <String, Map<String, double>>{};
    } catch (_) {
      return <String, Map<String, double>>{};
    }
  }

  Map<String, Map<String, double>> _decodeMap(Map decoded) {
    final result = <String, Map<String, double>>{};
    decoded.forEach((monthKey, value) {
      if (monthKey is! String || value is! Map) {
        return;
      }
      final balances = <String, double>{};
      value.forEach((accountId, balance) {
        if (accountId is! String) {
          return;
        }
        final parsed = balance is num
            ? balance.toDouble()
            : double.tryParse(balance.toString());
        // 残高は絶対値（正の値）で保存する契約。負値は破損データとして拒否する。
        if (parsed != null && parsed.isFinite && parsed >= 0) {
          balances[accountId] = parsed;
        }
      });
      result[monthKey] = balances;
    });
    return result;
  }
}
