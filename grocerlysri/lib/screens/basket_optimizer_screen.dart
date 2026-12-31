import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/basket_optimizer.dart';

/// "Where to Buy" Basket Optimizer: single-store optimal basket calculator
/// (with missing-item flags) and split-basket recommender.
class BasketOptimizerScreen extends StatefulWidget {
  const BasketOptimizerScreen({super.key});

  @override
  State<BasketOptimizerScreen> createState() => _BasketOptimizerScreenState();
}

class _BasketOptimizerScreenState extends State<BasketOptimizerScreen> {
  final _client = Supabase.instance.client;
  final _zipCtrl = TextEditingController();
  final _thresholdCtrl = TextEditingController(text: '5.00');
  final _penaltyCtrl = TextEditingController(text: '0.00');

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _products = [];
  final Set<String> _selectedProductIds = {};
  List<StorePrice> _prices = [];
  Map<String, String> _storeNames = {};
  Map<String, String> _productNames = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _zipCtrl.dispose();
    _thresholdCtrl.dispose();
    _penaltyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prods = await _client
          .from('canonical_products')
          .select('id, name, standard_unit')
          .order('name', ascending: true);
      final stores = await _client
          .from('stores')
          .select('id, name, zip_code');
      final latest = await _client
          .from('latest_store_prices')
          .select('canonical_product_id, store_id, unit_price');

      final storeMap = <String, String>{};
      final storeZips = <String, String>{};
      for (final s in (stores as List)) {
        final id = s['id'] as String;
        storeMap[id] = s['name']?.toString() ?? id;
        storeZips[id] = s['zip_code']?.toString() ?? '00000';
      }

      final prodList = List<Map<String, dynamic>>.from(prods as List);
      final prodMap = {
        for (final p in prodList) p['id'] as String: p['name']?.toString() ?? '',
      };

      final priceList = <StorePrice>[];
      for (final row in (latest as List)) {
        final sid = row['store_id'] as String;
        priceList.add(
          StorePrice(
            productId: row['canonical_product_id'] as String,
            storeId: sid,
            unitPrice: (row['unit_price'] as num).toDouble(),
            zipCode: storeZips[sid],
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _products = prodList;
        _storeNames = storeMap;
        _productNames = prodMap;
        _prices = priceList;
      });
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Database error (${e.code ?? 'RLS'}): ${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed to load basket data: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final selected = _selectedProductIds.toList();
    final threshold = double.tryParse(_thresholdCtrl.text.trim()) ?? 5.0;
    final penalty = double.tryParse(_penaltyCtrl.text.trim()) ?? 0.0;

    final singleBaskets = selected.isEmpty
        ? const <SingleStoreBasket>[]
        : BasketOptimizer.calculateSingleStoreBaskets(
            productIds: selected,
            prices: _prices,
            storeNames: _storeNames,
            zipFilter: _zipCtrl.text,
          );

    final splitRec = selected.isEmpty
        ? null
        : BasketOptimizer.recommendSplitBasket(
            productIds: selected,
            prices: _prices,
            storeNames: _storeNames,
            zipFilter: _zipCtrl.text,
            minSavingsThreshold: threshold,
            drivePenaltyPerExtraStore: penalty,
          );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(_error!, style: const TextStyle(color: Colors.red)),
          ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _zipCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'ZIP Filter (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _thresholdCtrl,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Min Split Savings (\$)',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _penaltyCtrl,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Drive Penalty / Store (\$)',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Select Shopping List Items (${_selectedProductIds.length})',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: _products.map((p) {
            final pid = p['id'] as String;
            final isSelected = _selectedProductIds.contains(pid);
            return FilterChip(
              label: Text(p['name']?.toString() ?? pid),
              selected: isSelected,
              onSelected: (v) {
                setState(() {
                  if (v) {
                    _selectedProductIds.add(pid);
                  } else {
                    _selectedProductIds.remove(pid);
                  }
                });
              },
            );
          }).toList(),
        ),
        if (splitRec != null) ...[
          const SizedBox(height: 20),
          Card(
            color: splitRec.shouldSplit ? Colors.green.shade50 : Colors.blue.shade50,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    splitRec.shouldSplit
                        ? 'Recommendation: Split Basket'
                        : 'Recommendation: Single Store',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(splitRec.reason),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text('Single-Store Ranking', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          ...singleBaskets.map((b) {
            final missingNames = b.missingProductIds
                .map((id) => _productNames[id] ?? id)
                .join(', ');
            return Card(
              child: ListTile(
                title: Text(b.storeName),
                subtitle: Text(
                  b.isComplete
                      ? 'All ${b.matchedCount} items available'
                      : 'Missing (${b.missingProductIds.length}): $missingNames',
                ),
                trailing: Text(
                  '\$${b.totalCost.toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            );
          }),
        ],
      ],
    );
  }
}
