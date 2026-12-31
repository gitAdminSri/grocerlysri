import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Queries `latest_store_prices` and displays each canonical product's
/// lowest-priced store, highest-priced store, and price spread.
class PriceComparisonScreen extends StatefulWidget {
  const PriceComparisonScreen({super.key});

  @override
  State<PriceComparisonScreen> createState() => _PriceComparisonScreenState();
}

class _PriceComparisonScreenState extends State<PriceComparisonScreen> {
  final _client = Supabase.instance.client;
  bool _loading = true;
  String? _error;
  List<_ProductSpread> _spreads = [];

  @override
  void initState() {
    super.initState();
    _loadPrices();
  }

  Future<void> _loadPrices() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _client
          .from('latest_store_prices')
          .select('canonical_product_id, store_id, unit_price, is_promo, observed_at');
      final products = await _client
          .from('canonical_products')
          .select('id, name, standard_unit');
      final stores = await _client
          .from('stores')
          .select('id, name, branch_name');

      final productMap = {
        for (final p in (products as List)) p['id'] as String: p as Map<String, dynamic>,
      };
      final storeMap = {
        for (final s in (stores as List)) s['id'] as String: s as Map<String, dynamic>,
      };

      final grouped = <String, List<Map<String, dynamic>>>{};
      for (final row in (rows as List)) {
        final r = row as Map<String, dynamic>;
        final pid = r['canonical_product_id'] as String;
        grouped.putIfAbsent(pid, () => []).add(r);
      }

      final spreads = <_ProductSpread>[];
      for (final entry in grouped.entries) {
        final list = entry.value;
        list.sort(
          (a, b) => (a['unit_price'] as num).compareTo(b['unit_price'] as num),
        );
        final low = list.first;
        final high = list.last;
        final product = productMap[entry.key];
        final lowStore = storeMap[low['store_id'] as String];
        final highStore = storeMap[high['store_id'] as String];

        spreads.add(
          _ProductSpread(
            productName: product?['name']?.toString() ?? entry.key,
            standardUnit: product?['standard_unit']?.toString() ?? 'unit',
            lowPrice: (low['unit_price'] as num).toDouble(),
            lowStore: lowStore?['name']?.toString() ?? 'Unknown',
            highPrice: (high['unit_price'] as num).toDouble(),
            highStore: highStore?['name']?.toString() ?? 'Unknown',
            storeCount: list.length,
          ),
        );
      }

      spreads.sort((a, b) => b.spread.compareTo(a.spread));

      if (!mounted) return;
      setState(() => _spreads = spreads);
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Database error (${e.code ?? 'RLS'}): ${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed to load price comparison: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        if (_error != null)
          MaterialBanner(
            backgroundColor: Colors.red.shade50,
            content: Text(_error!, style: TextStyle(color: Colors.red.shade900)),
            actions: [
              TextButton(
                onPressed: () => setState(() => _error = null),
                child: const Text('Dismiss'),
              ),
              TextButton(
                onPressed: _loadPrices,
                child: const Text('Retry'),
              ),
            ],
          ),
        Expanded(
          child: _spreads.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('No price observations yet.'),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _loadPrices,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Refresh'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadPrices,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _spreads.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final s = _spreads[index];
                      return Card(
                        child: ListTile(
                          title: Text('${s.productName} (per ${s.standardUnit})'),
                          subtitle: Text(
                            'Lowest: \$${s.lowPrice.toStringAsFixed(2)} @ ${s.lowStore}\n'
                            'Highest: \$${s.highPrice.toStringAsFixed(2)} @ ${s.highStore}',
                          ),
                          isThreeLine: true,
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Spread: \$${s.spread.toStringAsFixed(2)}',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Text('${s.storeCount} store(s)'),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class _ProductSpread {
  const _ProductSpread({
    required this.productName,
    required this.standardUnit,
    required this.lowPrice,
    required this.lowStore,
    required this.highPrice,
    required this.highStore,
    required this.storeCount,
  });

  final String productName;
  final String standardUnit;
  final double lowPrice;
  final String lowStore;
  final double highPrice;
  final String highStore;
  final int storeCount;

  double get spread => highPrice - lowPrice;
}
