import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/investment_asset.dart';
import 'package:my_web_app/models/investment_order.dart';
import 'package:my_web_app/services/investment_order_application_service.dart';

void main() {
  const service = InvestmentOrderApplicationService();

  group('InvestmentOrderApplicationService', () {
    test('creates a new holding from an executed order', () {
      final draft = service.applyExecution(order: _order());

      expect(draft.normalizedTicker, '1928');
      expect(draft.quantity, 1);
      expect(draft.buyPriceJpy, 3000);
      expect(draft.buyDate, DateTime(2026, 12, 14));
      expect(draft.accountType, InvestmentAccountType.tokutei);
    });

    test('includes the fee in the unit cost of a new holding', () {
      final draft = service.applyExecution(
        order: _order(quantity: 2, executedPriceJpy: 1000, feeJpy: 100),
      );

      expect(draft.quantity, 2);
      expect(draft.buyPriceJpy, 1050);
    });

    test('recomputes the weighted average for an existing holding', () {
      final draft = service.applyExecution(
        order: _order(quantity: 10, executedPriceJpy: 2000),
        existing: _asset(quantity: 10, buyPriceJpy: 1000),
      );

      expect(draft.quantity, 20);
      expect(draft.buyPriceJpy, 1500);
      expect(draft.buyDate, DateTime(2026, 6, 1));
    });

    test('includes the fee in the weighted average', () {
      final draft = service.applyExecution(
        order: _order(quantity: 10, executedPriceJpy: 2000, feeJpy: 100),
        existing: _asset(quantity: 10, buyPriceJpy: 1000),
      );

      expect(draft.buyPriceJpy, 1505);
    });

    test('rounds the average to 4 decimal places', () {
      final draft = service.applyExecution(
        order: _order(quantity: 2, executedPriceJpy: 101),
        existing: _asset(quantity: 1, buyPriceJpy: 100),
      );

      expect(draft.buyPriceJpy, closeTo(100.6667, 0.0000001));
    });

    test('rejects an order that was already applied', () {
      expect(
        () => service.applyExecution(
          order: _order(appliedAt: DateTime.utc(2026, 12, 14)),
        ),
        throwsStateError,
      );
    });

    test('rejects a reserved order and a sell order', () {
      expect(
        () => service.applyExecution(
          order: _order(status: InvestmentOrderStatus.reserved),
        ),
        throwsArgumentError,
      );
      expect(
        () => service.applyExecution(
          order: _order(side: InvestmentOrderSide.sell),
        ),
        throwsArgumentError,
      );
    });

    test('rejects a holding in a different account type', () {
      expect(
        () => service.applyExecution(
          order: _order(),
          existing: _asset(
            quantity: 1,
            buyPriceJpy: 2500,
            accountType: InvestmentAccountType.nisa,
          ),
        ),
        throwsArgumentError,
      );
    });
  });
}

InvestmentOrder _order({
  double quantity = 1,
  double executedPriceJpy = 3000,
  double feeJpy = 0,
  InvestmentOrderStatus status = InvestmentOrderStatus.executed,
  InvestmentOrderSide side = InvestmentOrderSide.buy,
  DateTime? appliedAt,
}) {
  return InvestmentOrder(
    id: 'order-1',
    userId: 'user-1',
    ticker: '1928',
    displayName: '積水ハウス',
    side: side,
    quantity: quantity,
    status: status,
    orderedOn: DateTime(2026, 12, 12),
    executionDate: DateTime(2026, 12, 14),
    executedPriceJpy: executedPriceJpy,
    feeJpy: feeJpy,
    appliedAt: appliedAt,
    createdAt: DateTime.utc(2026, 12, 12),
    updatedAt: DateTime.utc(2026, 12, 14),
  );
}

InvestmentAsset _asset({
  required double quantity,
  required double buyPriceJpy,
  InvestmentAccountType accountType = InvestmentAccountType.tokutei,
}) {
  return InvestmentAsset(
    id: 'asset-1',
    userId: 'user-1',
    assetType: InvestmentAssetType.stock,
    ticker: '1928',
    accountType: accountType,
    quantity: quantity,
    buyPriceJpy: buyPriceJpy,
    buyDate: DateTime(2026, 6, 1),
    currentPriceJpy: null,
    lastPricedAt: null,
    createdAt: DateTime.utc(2026, 6, 1),
    updatedAt: DateTime.utc(2026, 6, 1),
  );
}
