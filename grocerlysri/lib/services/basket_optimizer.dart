class StorePrice {
  const StorePrice({
    required this.productId,
    required this.storeId,
    required this.unitPrice,
    this.zipCode,
  });

  final String productId;
  final String storeId;
  final double unitPrice;
  final String? zipCode;
}

class SingleStoreBasket {
  const SingleStoreBasket({
    required this.storeId,
    required this.storeName,
    required this.totalCost,
    required this.missingProductIds,
    required this.matchedCount,
  });

  final String storeId;
  final String storeName;
  final double totalCost;
  final List<String> missingProductIds;
  final int matchedCount;

  bool get isComplete => missingProductIds.isEmpty;
}

class SplitBasketRecommendation {
  const SplitBasketRecommendation({
    required this.shouldSplit,
    required this.splitTotalCost,
    required this.adjustedSplitCost,
    required this.bestSingleStoreCost,
    required this.netSavings,
    required this.itemsByStore,
    required this.reason,
  });

  final bool shouldSplit;
  final double splitTotalCost;
  final double adjustedSplitCost;
  final double? bestSingleStoreCost;
  final double netSavings;
  final Map<String, List<String>> itemsByStore;
  final String reason;
}

/// Pure basket optimization engine for single-store and split-basket
/// "Where to Buy" recommendations.
class BasketOptimizer {
  static List<SingleStoreBasket> calculateSingleStoreBaskets({
    required List<String> productIds,
    required List<StorePrice> prices,
    required Map<String, String> storeNames,
    String? zipFilter,
  }) {
    final filtered = (zipFilter != null && zipFilter.trim().isNotEmpty)
        ? prices.where((p) => p.zipCode == zipFilter.trim()).toList()
        : prices;

    final byStore = <String, Map<String, double>>{};
    for (final p in filtered) {
      byStore.putIfAbsent(p.storeId, () => {})[p.productId] = p.unitPrice;
    }

    final results = <SingleStoreBasket>[];
    for (final entry in byStore.entries) {
      double total = 0;
      final missing = <String>[];
      int matched = 0;
      for (final pid in productIds) {
        final price = entry.value[pid];
        if (price == null) {
          missing.add(pid);
        } else {
          total += price;
          matched++;
        }
      }
      results.add(
        SingleStoreBasket(
          storeId: entry.key,
          storeName: storeNames[entry.key] ?? entry.key,
          totalCost: total,
          missingProductIds: missing,
          matchedCount: matched,
        ),
      );
    }

    results.sort((a, b) {
      final missingCmp = a.missingProductIds.length.compareTo(b.missingProductIds.length);
      if (missingCmp != 0) return missingCmp;
      return a.totalCost.compareTo(b.totalCost);
    });

    return results;
  }

  static SplitBasketRecommendation recommendSplitBasket({
    required List<String> productIds,
    required List<StorePrice> prices,
    required Map<String, String> storeNames,
    String? zipFilter,
    double minSavingsThreshold = 5.0,
    double drivePenaltyPerExtraStore = 0.0,
  }) {
    final singleBaskets = calculateSingleStoreBaskets(
      productIds: productIds,
      prices: prices,
      storeNames: storeNames,
      zipFilter: zipFilter,
    );

    final filtered = (zipFilter != null && zipFilter.trim().isNotEmpty)
        ? prices.where((p) => p.zipCode == zipFilter.trim()).toList()
        : prices;

    final itemsByStore = <String, List<String>>{};
    double splitTotal = 0;

    for (final pid in productIds) {
      final candidates = filtered.where((p) => p.productId == pid).toList();
      if (candidates.isEmpty) continue;
      candidates.sort((a, b) => a.unitPrice.compareTo(b.unitPrice));
      final best = candidates.first;
      splitTotal += best.unitPrice;
      itemsByStore.putIfAbsent(best.storeId, () => []).add(pid);
    }

    final completeSingles = singleBaskets.where((b) => b.isComplete).toList();
    if (completeSingles.isEmpty) {
      return SplitBasketRecommendation(
        shouldSplit: itemsByStore.length > 1,
        splitTotalCost: splitTotal,
        adjustedSplitCost: splitTotal,
        bestSingleStoreCost: null,
        netSavings: 0,
        itemsByStore: itemsByStore,
        reason: 'No single store has all items; splitting covers the most items.',
      );
    }

    final bestSingle = completeSingles.first;
    final extraStores = itemsByStore.length > 1 ? itemsByStore.length - 1 : 0;
    final adjustedSplit = splitTotal + (extraStores * drivePenaltyPerExtraStore);
    final netSavings = bestSingle.totalCost - adjustedSplit;
    final shouldSplit = itemsByStore.length > 1 && netSavings >= minSavingsThreshold;

    final reason = shouldSplit
        ? 'Splitting across ${itemsByStore.length} stores saves \$${netSavings.toStringAsFixed(2)} (meets \$${minSavingsThreshold.toStringAsFixed(2)} threshold).'
        : 'Stay at ${bestSingle.storeName}: split savings (\$${netSavings.toStringAsFixed(2)}) are below \$${minSavingsThreshold.toStringAsFixed(2)} threshold.';

    return SplitBasketRecommendation(
      shouldSplit: shouldSplit,
      splitTotalCost: splitTotal,
      adjustedSplitCost: adjustedSplit,
      bestSingleStoreCost: bestSingle.totalCost,
      netSavings: netSavings,
      itemsByStore: itemsByStore,
      reason: reason,
    );
  }
}
