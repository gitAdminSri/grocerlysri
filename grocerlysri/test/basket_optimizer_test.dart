import 'package:flutter_test/flutter_test.dart';
import 'package:grocerlysri/services/basket_optimizer.dart';

void main() {
  const prices = [
    StorePrice(productId: 'milk', storeId: 's1', unitPrice: 3.50, zipCode: '94105'),
    StorePrice(productId: 'eggs', storeId: 's1', unitPrice: 4.50, zipCode: '94105'),
    StorePrice(productId: 'milk', storeId: 's2', unitPrice: 2.00, zipCode: '94105'),
    StorePrice(productId: 'eggs', storeId: 's2', unitPrice: 7.00, zipCode: '94105'),
    StorePrice(productId: 'milk', storeId: 's3', unitPrice: 1.50, zipCode: '94105'),
  ];
  const storeNames = {'s1': 'Store A', 's2': 'Store B', 's3': 'Store C'};

  test('calculateSingleStoreBaskets ranks complete baskets before incomplete', () {
    final baskets = BasketOptimizer.calculateSingleStoreBaskets(
      productIds: ['milk', 'eggs'],
      prices: prices,
      storeNames: storeNames,
    );

    expect(baskets.first.storeId, 's1');
    expect(baskets.first.totalCost, 8.00);
    expect(baskets.first.isComplete, isTrue);

    expect(baskets.last.storeId, 's3');
    expect(baskets.last.missingProductIds, ['eggs']);
  });

  test('recommendSplitBasket respects minSavingsThreshold and drivePenalty', () {
    final recLowThreshold = BasketOptimizer.recommendSplitBasket(
      productIds: ['milk', 'eggs'],
      prices: prices,
      storeNames: storeNames,
      minSavingsThreshold: 1.50,
    );
    expect(recLowThreshold.shouldSplit, isTrue);
    expect(recLowThreshold.netSavings, closeTo(2.00, 0.001));

    final recWithPenalty = BasketOptimizer.recommendSplitBasket(
      productIds: ['milk', 'eggs'],
      prices: prices,
      storeNames: storeNames,
      minSavingsThreshold: 1.50,
      drivePenaltyPerExtraStore: 1.00,
    );
    expect(recWithPenalty.shouldSplit, isFalse);
  });
}
