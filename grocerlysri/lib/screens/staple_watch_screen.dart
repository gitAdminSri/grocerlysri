import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Displays staple `canonical_products` and highlights price drops where
/// `latest_store_prices` is below the user's target price.
class StapleWatchScreen extends StatefulWidget {
  const StapleWatchScreen({super.key});

  @override
  State<StapleWatchScreen> createState() => _StapleWatchScreenState();
}

class _StapleWatchScreenState extends State<StapleWatchScreen> {
  final _client = Supabase.instance.client;
  final Map<String, double> _targets = {};
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _products = [];
  Map<String, double> _latestLow = {};

  @override
  void initState() {
    super.initState();
    _load();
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
      final prices = await _client
          .from('latest_store_prices')
          .select('canonical_product_id, unit_price');

      final lowMap = <String, double>{};
      for (final row in (prices as List)) {
        final pid = row['canonical_product_id'] as String;
        final price = (row['unit_price'] as num).toDouble();
        if (!lowMap.containsKey(pid) || price < lowMap[pid]!) {
          lowMap[pid] = price;
        }
      }

      if (!mounted) return;
      setState(() {
        _products = List<Map<String, dynamic>>.from(prods as List);
        _latestLow = lowMap;
      });
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Database error (${e.code ?? 'RLS'}): ${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed to load staples: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setTarget(Map<String, dynamic> product) async {
    final pid = product['id'] as String;
    final ctrl = TextEditingController(
      text: _targets[pid]?.toStringAsFixed(2) ?? '',
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Target Price for ${product['name']}'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Target unit price (\$)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Watch'),
          ),
        ],
      ),
    );
    if (saved == true) {
      final val = double.tryParse(ctrl.text.trim());
      if (val != null && val > 0 && mounted) {
        setState(() => _targets[pid] = val);
      }
    }
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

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
            ],
          ),
        Expanded(
          child: _products.isEmpty
              ? const Center(child: Text('No canonical products yet.'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _products.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final p = _products[index];
                    final pid = p['id'] as String;
                    final currentLow = _latestLow[pid];
                    final target = _targets[pid];
                    final isDrop = target != null &&
                        currentLow != null &&
                        currentLow <= target;

                    return Card(
                      color: isDrop ? Colors.green.shade50 : null,
                      child: ListTile(
                        title: Text('${p['name']} (${p['standard_unit']})'),
                        subtitle: Text(
                          'Current low: ${currentLow != null ? '\$${currentLow.toStringAsFixed(2)}' : 'N/A'}'
                          '${target != null ? ' • Target: \$${target.toStringAsFixed(2)}' : ''}',
                        ),
                        trailing: OutlinedButton.icon(
                          onPressed: () => _setTarget(p),
                          icon: Icon(
                            isDrop ? Icons.notifications_active : Icons.notifications_none,
                          ),
                          label: Text(target == null ? 'Watch' : 'Edit'),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
