import 'investment_asset.dart';

/// Latest cash / buying-power snapshot for one broker account, plus the
/// funding plan memo. This is a display-only breakdown of what is inside
/// the broker account; the workbook account balance stays the single
/// source for asset totals, so these figures are never added on top.
class InvestmentAccountSummary {
  const InvestmentAccountSummary({
    required this.id,
    required this.userId,
    required this.brokerLabel,
    this.cashJpy,
    this.buyingPowerJpy,
    this.fundingAmountJpy,
    this.fundingDayOfMonth,
    this.nextFundingDate,
    this.memo,
    required this.recordedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String brokerLabel;
  final double? cashJpy;
  final double? buyingPowerJpy;
  final double? fundingAmountJpy;
  final int? fundingDayOfMonth;
  final DateTime? nextFundingDate;
  final String? memo;
  final DateTime recordedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Whether this snapshot is older than the shared staleness threshold
  /// (7 days, the same rule as stale holding prices).
  bool isStaleAt(DateTime reference) {
    return reference.difference(recordedAt) >
        const Duration(days: investmentStalenessThresholdDays);
  }

  factory InvestmentAccountSummary.fromMap(Map<String, dynamic> row) {
    return InvestmentAccountSummary(
      id: _requiredString(row, 'id'),
      userId: _requiredString(row, 'user_id'),
      brokerLabel: _requiredString(row, 'broker_label'),
      cashJpy: _nullableDouble(row['cash_jpy']),
      buyingPowerJpy: _nullableDouble(row['buying_power_jpy']),
      fundingAmountJpy: _nullableDouble(row['funding_amount_jpy']),
      fundingDayOfMonth: _nullableInt(row['funding_day_of_month']),
      nextFundingDate: _nullableDate(row['next_funding_date']),
      memo: _optionalText(row['memo']),
      recordedAt: _requiredDate(row, 'recorded_at'),
      createdAt: _requiredDate(row, 'created_at'),
      updatedAt: _requiredDate(row, 'updated_at'),
    );
  }

  InvestmentAccountSummaryDraft toDraft() {
    return InvestmentAccountSummaryDraft(
      brokerLabel: brokerLabel,
      cashJpy: cashJpy,
      buyingPowerJpy: buyingPowerJpy,
      fundingAmountJpy: fundingAmountJpy,
      fundingDayOfMonth: fundingDayOfMonth,
      nextFundingDate: nextFundingDate,
      memo: memo,
      recordedAt: recordedAt,
    );
  }
}

class InvestmentAccountSummaryDraft {
  const InvestmentAccountSummaryDraft({
    required this.brokerLabel,
    this.cashJpy,
    this.buyingPowerJpy,
    this.fundingAmountJpy,
    this.fundingDayOfMonth,
    this.nextFundingDate,
    this.memo,
    this.recordedAt,
  });

  final String brokerLabel;
  final double? cashJpy;
  final double? buyingPowerJpy;
  final double? fundingAmountJpy;
  final int? fundingDayOfMonth;
  final DateTime? nextFundingDate;
  final String? memo;
  final DateTime? recordedAt;

  Map<String, dynamic> toInsertMap({required String userId}) {
    if (userId.trim().isEmpty) {
      throw ArgumentError.value(userId, 'userId', 'must not be empty');
    }
    return <String, dynamic>{'user_id': userId.trim(), ...toUpdateMap()};
  }

  Map<String, dynamic> toUpdateMap() {
    _validate();
    return <String, dynamic>{
      'broker_label': brokerLabel.trim(),
      'cash_jpy': cashJpy,
      'buying_power_jpy': buyingPowerJpy,
      'funding_amount_jpy': fundingAmountJpy,
      'funding_day_of_month': fundingDayOfMonth,
      'next_funding_date': _dateOnly(nextFundingDate),
      'memo': _optionalText(memo),
      if (recordedAt != null)
        'recorded_at': recordedAt!.toUtc().toIso8601String(),
    };
  }

  void _validate() {
    if (brokerLabel.trim().isEmpty) {
      throw ArgumentError.value(
        brokerLabel,
        'brokerLabel',
        'must not be empty',
      );
    }
    for (final entry in <String, double?>{
      'cashJpy': cashJpy,
      'buyingPowerJpy': buyingPowerJpy,
      'fundingAmountJpy': fundingAmountJpy,
    }.entries) {
      final value = entry.value;
      if (value != null && (!value.isFinite || value < 0)) {
        throw ArgumentError.value(value, entry.key, 'must be non-negative');
      }
    }
    final day = fundingDayOfMonth;
    if (day != null && (day < 1 || day > 31)) {
      throw ArgumentError.value(day, 'fundingDayOfMonth', 'must be 1-31');
    }
  }
}

String _requiredString(Map<String, dynamic> row, String key) {
  final value = row[key]?.toString().trim() ?? '';
  if (value.isEmpty) {
    throw FormatException('Missing $key in investment account summary row');
  }
  return value;
}

double? _nullableDouble(Object? value) {
  if (value == null) {
    return null;
  }
  if (value is num) {
    return value.toDouble();
  }
  return double.tryParse(value.toString());
}

int? _nullableInt(Object? value) {
  if (value == null) {
    return null;
  }
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse(value.toString());
}

DateTime _requiredDate(Map<String, dynamic> row, String key) {
  final value = _nullableDate(row[key]);
  if (value == null) {
    throw FormatException(
      'Missing or invalid $key in investment account summary row',
    );
  }
  return value;
}

DateTime? _nullableDate(Object? value) {
  if (value == null) {
    return null;
  }
  return DateTime.tryParse(value.toString());
}

String? _dateOnly(DateTime? value) {
  if (value == null) {
    return null;
  }
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '${value.year}-$month-$day';
}

String? _optionalText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}
