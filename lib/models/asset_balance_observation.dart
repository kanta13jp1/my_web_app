import 'package:intl/intl.dart';

/// A saved balance row. Reading or displaying it never changes financial data.
class AssetBalanceObservation {
  const AssetBalanceObservation({
    required this.accountName,
    required this.amount,
    required this.recordedAt,
    this.id,
    this.availableCredit,
  });

  factory AssetBalanceObservation.fromRow(Map<String, dynamic> row) {
    return AssetBalanceObservation(
      id: (row['id'] as num?)?.toInt(),
      accountName: row['title'] as String,
      amount: (row['amount'] as num).toDouble(),
      recordedAt: DateTime.parse(row['created_at'] as String),
      availableCredit: (row['available_credit'] as num?)?.toDouble(),
    );
  }

  final int? id;
  final String accountName;
  final double amount;
  final DateTime recordedAt;

  /// 利用可能額 (available credit) observed together with this balance.
  ///
  /// Display-only ancillary information: it is never summed into total
  /// assets, total liabilities, or net worth. Accounts that share one
  /// credit frame record the same shared value on each account, and
  /// consumers must show it per account without aggregating it.
  final double? availableCredit;

  /// Japan's offset is fixed; do not depend on the browser or CI time zone.
  String get timestampLabel {
    final japanTime = recordedAt.toUtc().add(const Duration(hours: 9));
    return '${DateFormat('yyyy-MM-dd HH:mm').format(japanTime)} JST';
  }

  static int newestFirst(
    AssetBalanceObservation left,
    AssetBalanceObservation right,
  ) {
    final time = right.recordedAt.compareTo(left.recordedAt);
    return time != 0 ? time : (right.id ?? 0).compareTo(left.id ?? 0);
  }
}
