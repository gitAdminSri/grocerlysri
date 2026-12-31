import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// In-aisle barcode / product lookup compared against historical low prices
/// from `price_observations`.
class BarcodeLookupScreen extends StatefulWidget {
  const BarcodeLookupScreen({super.key});

  @override
  State<BarcodeLookupScreen> createState() => _BarcodeLookupScreenState();
}

class _BarcodeLookupScreenState extends State<BarcodeLookupScreen> {
  final _client = Supabase.instance.client;
  final _queryCtrl = TextEditingController();
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _results = [];

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _queryCtrl.text.trim();
    if (q.isEmpty) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final products = await _client
          .from('canonical_products')
          .select('id, name, category, standard_unit')
          .ilike('name', '%$q%')
          .limit(20);

      final enriched = <Map<String, dynamic>>[];
      for (final p in (products as List)) {
        final prod = Map<String, dynamic>.from(p as Map);
        final obs = await _client
            .from('price_observations')
            .select('unit_price, observed_at, stores(name)')
            .eq('canonical_product_id', prod['id'])
            .order('unit_price', ascending: true)
            .limit(1);

        final lowest = (obs as List).isNotEmpty ? obs.first : null;
        prod['lowest_price'] = lowest?['unit_price'];
        prod['lowest_store'] = (lowest?['stores'] as Map<String, dynamic>?)?['name'];
        enriched.add(prod);
      }

      if (!mounted) return;
      setState(() => _results = enriched);
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Database error (${e.code ?? 'RLS'}): ${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Lookup failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _queryCtrl,
                  onSubmitted: (_) => _search(),
                  decoration: const InputDecoration(
                    labelText: 'Search product or scan barcode',
                    prefixIcon: Icon(Icons.qr_code_scanner),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _loading ? null : _search,
                child: const Text('Lookup'),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          const SizedBox(height: 12),
          if (_loading)
            const LinearProgressIndicator()
          else
            Expanded(
              child: _results.isEmpty
                  ? const Center(
                      child: Text('Search a product to check its historical low price.'),
                    )
                  : ListView.separated(
                      itemCount: _results.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = _results[index];
                        final low = item['lowest_price'];
                        final store = item['lowest_store'];
                        return Card(
                          child: ListTile(
                            title: Text('${item['name']} (${item['standard_unit']})'),
                            subtitle: Text(
                              low != null
                                  ? 'Historical Low: \$$low @ ${store ?? 'Unknown'}'
                                  : 'No price observations yet',
                            ),
                          ),
                        );
                      },
                    ),
            ),
        ],
      ),
    );
  }
}
