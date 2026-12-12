import '../models/investment_asset.dart';

class InvestmentAssetValuation {
  const InvestmentAssetValuation({
    required this.asset,
    required this.acquisitionCostJpy,
    required this.marketValueJpy,
    required this.unrealizedGainLossJpy,
    required this.unrealizedGainLossRate,
    required this.expectedAnnualDividendJpy,
  });

  final InvestmentAsset asset;
  final double acquisitionCostJpy;
  final double? marketValueJpy;
  final double? unrealizedGainLossJpy;
  final double? unrealizedGainLossRate;

  /// Quantity x per-share annual dividend. Null when the per-share
  /// dividend has not been entered for this holding.
  final double? expectedAnnualDividendJpy;

  bool get isPriced => marketValueJpy != null;
}

class InvestmentPortfolioValuation {
  const InvestmentPortfolioValuation({
    required this.items,
    required this.totalAcquisitionCostJpy,
    required this.pricedAcquisitionCostJpy,
    required this.pricedMarketValueJpy,
    required this.totalUnrealizedGainLossJpy,
    required this.unpricedAssetCount,
    required this.totalExpectedAnnualDividendJpy,
    required this.dividendEnteredAssetCount,
  });

  final List<InvestmentAssetValuation> items;
  final double totalAcquisitionCostJpy;
  final double pricedAcquisitionCostJpy;
  final double pricedMarketValueJpy;
  final double totalUnrealizedGainLossJpy;
  final int unpricedAssetCount;

  /// Sum over holdings whose per-share dividend has been entered.
  /// Holdings without an entered dividend are excluded, never treated
  /// as zero-dividend, and are visible via [dividendEnteredAssetCount].
  final double totalExpectedAnnualDividendJpy;
  final int dividendEnteredAssetCount;

  bool get isComplete => unpricedAssetCount == 0;

  double? get totalUnrealizedGainLossRate {
    if (pricedAcquisitionCostJpy == 0) {
      return pricedMarketValueJpy == 0 ? 0 : null;
    }
    return totalUnrealizedGainLossJpy / pricedAcquisitionCostJpy;
  }
}

class InvestmentValuationService {
  const InvestmentValuationService();

  InvestmentAssetValuation evaluate(InvestmentAsset asset) {
    final acquisitionCost = asset.quantity * asset.buyPriceJpy;
    final perShareDividend = asset.annualDividendPerShareJpy;
    final expectedDividend =
        perShareDividend == null ? null : asset.quantity * perShareDividend;
    final currentPrice = asset.currentPriceJpy;
    if (currentPrice == null) {
      return InvestmentAssetValuation(
        asset: asset,
        acquisitionCostJpy: acquisitionCost,
        marketValueJpy: null,
        unrealizedGainLossJpy: null,
        unrealizedGainLossRate: null,
        expectedAnnualDividendJpy: expectedDividend,
      );
    }

    final marketValue = asset.quantity * currentPrice;
    final gainLoss = marketValue - acquisitionCost;
    return InvestmentAssetValuation(
      asset: asset,
      acquisitionCostJpy: acquisitionCost,
      marketValueJpy: marketValue,
      unrealizedGainLossJpy: gainLoss,
      unrealizedGainLossRate:
          acquisitionCost == 0 ? null : gainLoss / acquisitionCost,
      expectedAnnualDividendJpy: expectedDividend,
    );
  }

  /// A priced holding is stale when its price timestamp is older than
  /// the shared threshold (7 days). A price without any timestamp counts
  /// as stale because its age is unknown. Unpriced holdings are not
  /// stale; they are reported through the unpriced count instead.
  bool isPriceStale(InvestmentAsset asset, {required DateTime reference}) {
    if (asset.currentPriceJpy == null) {
      return false;
    }
    final pricedAt = asset.lastPricedAt;
    if (pricedAt == null) {
      return true;
    }
    return reference.difference(pricedAt) >
        const Duration(days: investmentStalenessThresholdDays);
  }

  int countStalePrices(
    Iterable<InvestmentAsset> assets, {
    required DateTime reference,
  }) {
    var count = 0;
    for (final asset in assets) {
      if (isPriceStale(asset, reference: reference)) {
        count++;
      }
    }
    return count;
  }

  InvestmentPortfolioValuation summarize(Iterable<InvestmentAsset> assets) {
    final items = assets.map(evaluate).toList(growable: false);
    var totalAcquisitionCost = 0.0;
    var pricedAcquisitionCost = 0.0;
    var pricedMarketValue = 0.0;
    var totalGainLoss = 0.0;
    var unpricedAssetCount = 0;
    var totalExpectedDividend = 0.0;
    var dividendEnteredAssetCount = 0;

    for (final item in items) {
      totalAcquisitionCost += item.acquisitionCostJpy;
      final expectedDividend = item.expectedAnnualDividendJpy;
      if (expectedDividend != null) {
        totalExpectedDividend += expectedDividend;
        dividendEnteredAssetCount++;
      }
      final marketValue = item.marketValueJpy;
      final gainLoss = item.unrealizedGainLossJpy;
      if (marketValue == null || gainLoss == null) {
        unpricedAssetCount++;
        continue;
      }
      pricedAcquisitionCost += item.acquisitionCostJpy;
      pricedMarketValue += marketValue;
      totalGainLoss += gainLoss;
    }

    return InvestmentPortfolioValuation(
      items: items,
      totalAcquisitionCostJpy: totalAcquisitionCost,
      pricedAcquisitionCostJpy: pricedAcquisitionCost,
      pricedMarketValueJpy: pricedMarketValue,
      totalUnrealizedGainLossJpy: totalGainLoss,
      unpricedAssetCount: unpricedAssetCount,
      totalExpectedAnnualDividendJpy: totalExpectedDividend,
      dividendEnteredAssetCount: dividendEnteredAssetCount,
    );
  }
}
