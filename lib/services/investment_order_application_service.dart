import '../models/investment_asset.dart';
import '../models/investment_order.dart';

/// Pure calculation that reflects an executed buy order into a holding.
///
/// The average acquisition price rule is fixed here so every caller
/// (the order UI in PR2, future automation) shares exactly one formula:
///
///   new average = (existing qty x existing average
///                  + executed qty x executed price + fee)
///                 / (existing qty + executed qty)
///
/// The fee is part of the acquisition cost, matching the tax treatment
/// of acquisition expenses. Holdings are keyed by (ticker, accountType);
/// an order never merges into a holding of a different account type.
/// The result is rounded to 4 decimal places, the storage precision of
/// buy_price_jpy (numeric(20, 4)).
class InvestmentOrderApplicationService {
  const InvestmentOrderApplicationService();

  /// Returns the draft to create (no [existing] holding) or to update
  /// [existing] with. Throws when the order is not applicable: it must
  /// be an executed buy order that has not been applied yet.
  InvestmentAssetDraft applyExecution({
    required InvestmentOrder order,
    InvestmentAsset? existing,
  }) {
    if (order.appliedAt != null) {
      throw StateError('Order ${order.id} was already applied');
    }
    if (order.status != InvestmentOrderStatus.executed) {
      throw ArgumentError.value(
        order.status.storageKey,
        'order.status',
        'only executed orders can be applied',
      );
    }
    if (order.side != InvestmentOrderSide.buy) {
      throw ArgumentError.value(
        order.side.storageKey,
        'order.side',
        'only buy orders can be applied to holdings',
      );
    }
    final executedPrice = order.executedPriceJpy;
    if (executedPrice == null) {
      throw ArgumentError('executedPriceJpy is required to apply an order');
    }

    if (existing == null) {
      final unitCost = executedPrice + order.feeJpy / order.quantity;
      return InvestmentAssetDraft(
        assetType: InvestmentAssetType.stock,
        ticker: order.ticker,
        displayName: order.displayName,
        accountType: order.accountType,
        quantity: order.quantity,
        buyPriceJpy: _round4(unitCost),
        buyDate: order.executionDate ?? order.orderedOn,
      );
    }

    if (normalizeInvestmentTicker(existing.ticker) !=
        normalizeInvestmentTicker(order.ticker)) {
      throw ArgumentError(
        'Order ticker ${order.ticker} does not match holding ${existing.ticker}',
      );
    }
    if (existing.accountType != order.accountType) {
      throw ArgumentError(
        'Order account type ${order.accountType.storageKey} does not match '
        'holding ${existing.accountType.storageKey}',
      );
    }

    final newQuantity = existing.quantity + order.quantity;
    final totalCost = existing.quantity * existing.buyPriceJpy +
        order.quantity * executedPrice +
        order.feeJpy;
    final draft = existing.toDraft();
    return InvestmentAssetDraft(
      assetType: draft.assetType,
      ticker: draft.ticker,
      existingTicker: draft.existingTicker,
      displayName: draft.displayName,
      accountType: draft.accountType,
      quantity: newQuantity,
      buyPriceJpy: _round4(totalCost / newQuantity),
      buyDate: draft.buyDate,
      currentPriceJpy: draft.currentPriceJpy,
      lastPricedAt: draft.lastPricedAt,
      annualDividendPerShareJpy: draft.annualDividendPerShareJpy,
    );
  }

  static double _round4(double value) => (value * 10000).round() / 10000;
}
