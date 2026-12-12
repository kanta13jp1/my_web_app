import 'investment_asset.dart';

enum InvestmentOrderSide {
  buy('buy'),
  sell('sell');

  const InvestmentOrderSide(this.storageKey);

  final String storageKey;

  static InvestmentOrderSide fromStorageKey(String value) {
    return values.firstWhere(
      (side) => side.storageKey == value,
      orElse: () =>
          throw FormatException('Unsupported investment order side: $value'),
    );
  }
}

enum InvestmentOrderStatus {
  reserved('reserved'),
  executed('executed'),
  cancelled('cancelled');

  const InvestmentOrderStatus(this.storageKey);

  final String storageKey;

  static InvestmentOrderStatus fromStorageKey(String value) {
    return values.firstWhere(
      (status) => status.storageKey == value,
      orElse: () =>
          throw FormatException('Unsupported investment order status: $value'),
    );
  }
}

/// An investment order tracked separately from holdings. An order only
/// becomes a holding when an executed order is reflected into
/// `investment_assets`; [appliedAt] records that reflection so the same
/// order can never be applied twice.
class InvestmentOrder {
  const InvestmentOrder({
    required this.id,
    required this.userId,
    required this.ticker,
    this.displayName,
    this.side = InvestmentOrderSide.buy,
    this.orderKind = 'petit_market',
    required this.quantity,
    this.accountType = InvestmentAccountType.tokutei,
    this.status = InvestmentOrderStatus.reserved,
    required this.orderedOn,
    this.executionDate,
    this.executedPriceJpy,
    this.feeJpy = 0,
    this.note,
    this.appliedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String ticker;
  final String? displayName;
  final InvestmentOrderSide side;
  final String orderKind;
  final double quantity;
  final InvestmentAccountType accountType;
  final InvestmentOrderStatus status;
  final DateTime orderedOn;
  final DateTime? executionDate;
  final double? executedPriceJpy;
  final double feeJpy;
  final String? note;
  final DateTime? appliedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isApplicable =>
      status == InvestmentOrderStatus.executed && appliedAt == null;

  factory InvestmentOrder.fromMap(Map<String, dynamic> row) {
    return InvestmentOrder(
      id: _requiredString(row, 'id'),
      userId: _requiredString(row, 'user_id'),
      ticker: _requiredString(row, 'ticker'),
      displayName: _optionalText(row['display_name']),
      side: InvestmentOrderSide.fromStorageKey(
        _optionalKey(row['side'], InvestmentOrderSide.buy.storageKey),
      ),
      orderKind: _optionalKey(row['order_kind'], 'petit_market'),
      quantity: _requiredDouble(row, 'quantity'),
      accountType: _accountType(row['account_type']),
      status: InvestmentOrderStatus.fromStorageKey(
        _optionalKey(row['status'], InvestmentOrderStatus.reserved.storageKey),
      ),
      orderedOn: _requiredDate(row, 'ordered_on'),
      executionDate: _nullableDate(row['execution_date']),
      executedPriceJpy: _nullableDouble(row['executed_price_jpy']),
      feeJpy: _nullableDouble(row['fee_jpy']) ?? 0,
      note: _optionalText(row['note']),
      appliedAt: _nullableDate(row['applied_at']),
      createdAt: _requiredDate(row, 'created_at'),
      updatedAt: _requiredDate(row, 'updated_at'),
    );
  }

  InvestmentOrderDraft toDraft() {
    return InvestmentOrderDraft(
      ticker: ticker,
      existingTicker: ticker,
      displayName: displayName,
      side: side,
      orderKind: orderKind,
      quantity: quantity,
      accountType: accountType,
      status: status,
      orderedOn: orderedOn,
      executionDate: executionDate,
      executedPriceJpy: executedPriceJpy,
      feeJpy: feeJpy,
      note: note,
      appliedAt: appliedAt,
    );
  }
}

class InvestmentOrderDraft {
  const InvestmentOrderDraft({
    required this.ticker,
    this.existingTicker,
    this.displayName,
    this.side = InvestmentOrderSide.buy,
    this.orderKind = 'petit_market',
    required this.quantity,
    this.accountType = InvestmentAccountType.tokutei,
    this.status = InvestmentOrderStatus.reserved,
    required this.orderedOn,
    this.executionDate,
    this.executedPriceJpy,
    this.feeJpy = 0,
    this.note,
    this.appliedAt,
  });

  final String ticker;
  final String? existingTicker;
  final String? displayName;
  final InvestmentOrderSide side;
  final String orderKind;
  final double quantity;
  final InvestmentAccountType accountType;
  final InvestmentOrderStatus status;
  final DateTime orderedOn;
  final DateTime? executionDate;
  final double? executedPriceJpy;
  final double feeJpy;
  final String? note;
  final DateTime? appliedAt;

  String get normalizedTicker => normalizeInvestmentTicker(ticker);

  Map<String, dynamic> toInsertMap({required String userId}) {
    if (userId.trim().isEmpty) {
      throw ArgumentError.value(userId, 'userId', 'must not be empty');
    }
    return <String, dynamic>{'user_id': userId.trim(), ...toUpdateMap()};
  }

  Map<String, dynamic> toUpdateMap() {
    _validate();
    return <String, dynamic>{
      'ticker': normalizedTicker,
      'display_name': _optionalText(displayName),
      'side': side.storageKey,
      'order_kind': orderKind.trim(),
      'quantity': quantity,
      'account_type': accountType.storageKey,
      'status': status.storageKey,
      'ordered_on': _dateOnly(orderedOn),
      'execution_date': _dateOnly(executionDate),
      'executed_price_jpy': executedPriceJpy,
      'fee_jpy': feeJpy,
      'note': _optionalText(note),
      'applied_at': appliedAt?.toUtc().toIso8601String(),
    };
  }

  void _validate() {
    switch (investmentTickerValidationError(
      ticker,
      existingTicker: existingTicker,
    )) {
      case InvestmentTickerValidationError.empty:
        throw ArgumentError.value(ticker, 'ticker', 'must not be empty');
      case InvestmentTickerValidationError.invalidFormat:
        throw ArgumentError.value(
          ticker,
          'ticker',
          'must be 1-32 chars of A-Z, 0-9, dot, underscore, colon, or hyphen',
        );
      case null:
        break;
    }
    if (orderKind.trim().isEmpty) {
      throw ArgumentError.value(orderKind, 'orderKind', 'must not be empty');
    }
    if (!quantity.isFinite || quantity <= 0) {
      throw ArgumentError.value(quantity, 'quantity', 'must be positive');
    }
    final executedPrice = executedPriceJpy;
    if (executedPrice != null &&
        (!executedPrice.isFinite || executedPrice < 0)) {
      throw ArgumentError.value(
        executedPrice,
        'executedPriceJpy',
        'must be non-negative',
      );
    }
    if (!feeJpy.isFinite || feeJpy < 0) {
      throw ArgumentError.value(feeJpy, 'feeJpy', 'must be non-negative');
    }
    if (status == InvestmentOrderStatus.executed && executedPrice == null) {
      throw ArgumentError(
        'executedPriceJpy is required when status is executed',
      );
    }
    if (appliedAt != null && status != InvestmentOrderStatus.executed) {
      throw ArgumentError('appliedAt requires status executed');
    }
  }
}

String _requiredString(Map<String, dynamic> row, String key) {
  final value = row[key]?.toString().trim() ?? '';
  if (value.isEmpty) {
    throw FormatException('Missing $key in investment order row');
  }
  return value;
}

String _optionalKey(Object? value, String fallback) {
  final key = value?.toString().trim() ?? '';
  return key.isEmpty ? fallback : key;
}

double _requiredDouble(Map<String, dynamic> row, String key) {
  final value = _nullableDouble(row[key]);
  if (value == null) {
    throw FormatException('Missing or invalid $key in investment order row');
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

DateTime _requiredDate(Map<String, dynamic> row, String key) {
  final value = _nullableDate(row[key]);
  if (value == null) {
    throw FormatException('Missing or invalid $key in investment order row');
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

InvestmentAccountType _accountType(Object? value) {
  final key = value?.toString().trim() ?? '';
  if (key.isEmpty) {
    return InvestmentAccountType.tokutei;
  }
  return InvestmentAccountType.fromStorageKey(key);
}
