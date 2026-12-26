import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 月次黒字額を株式投資へ回した記録 (monthKey -> 金額・記録日時)。
///
/// 資産残高そのものは書き換えない。あくまで「黒字を投資へ回した」事実の
/// チェック記録であり、実際の証券口座残高は従来どおり別途記録される。
class AssetSurplusInvestmentRecord {
  final String monthKey;
  final double amount;
  final DateTime recordedAt;

  const AssetSurplusInvestmentRecord({
    required this.monthKey,
    required this.amount,
    required this.recordedAt,
  });
}

class AssetSurplusInvestmentStore {
  final String? ownerId;

  const AssetSurplusInvestmentStore.forOwner(this.ownerId);

  String get storageKey {
    final owner = ownerId;
    if (owner == null || owner.trim().isEmpty) {
      throw StateError('Sign in required for surplus investment records');
    }
    return 'asset_surplus_investment_records_v1_${Uri.encodeComponent(owner)}';
  }

  Future<Map<String, AssetSurplusInvestmentRecord>> load({
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final raw = store.getString(storageKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      return decode(jsonDecode(raw));
    } catch (_) {
      return {};
    }
  }

  Future<void> saveRecord(
    AssetSurplusInvestmentRecord record, {
    SharedPreferences? prefs,
  }) async {
    final store = prefs ?? await SharedPreferences.getInstance();
    final records = await load(prefs: store);
    records[record.monthKey] = record;
    if (!await store.setString(storageKey, jsonEncode(encode(records)))) {
      throw StateError('Could not save surplus investment record');
    }
  }

  static Map<String, dynamic> encode(
    Map<String, AssetSurplusInvestmentRecord> records,
  ) {
    return {
      for (final entry in records.entries)
        if (entry.value.amount.isFinite && entry.value.amount > 0)
          entry.key: {
            'amount': entry.value.amount,
            'recordedAt': entry.value.recordedAt.toIso8601String(),
          },
    };
  }

  static Map<String, AssetSurplusInvestmentRecord> decode(dynamic value) {
    final result = <String, AssetSurplusInvestmentRecord>{};
    if (value is! Map) return result;
    value.forEach((dynamic key, dynamic raw) {
      if (key is! String || raw is! Map) return;
      final amount = raw['amount'];
      final recordedAt = DateTime.tryParse(raw['recordedAt']?.toString() ?? '');
      if (amount is num &&
          amount.isFinite &&
          amount > 0 &&
          recordedAt != null) {
        result[key] = AssetSurplusInvestmentRecord(
          monthKey: key,
          amount: amount.toDouble(),
          recordedAt: recordedAt,
        );
      }
    });
    return result;
  }
}
