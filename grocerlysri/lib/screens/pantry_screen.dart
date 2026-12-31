import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Pantry & Inventory tracking with low-stock and expiry alerts,
/// plus one-tap restock to the active shopping list.
class PantryScreen extends StatefulWidget {
  const PantryScreen({super.key});

  @override
  State<PantryScreen> createState() => _PantryScreenState();
}

class _PantryScreenState extends State<PantryScreen> {
  final _client = Supabase.instance.client;
  final _nameCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _thresholdCtrl = TextEditingController(text: '1');
  DateTime? _expiresAt;

  bool _loading = true;
  String? _error;
  String? _info;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _qtyCtrl.dispose();
    _thresholdCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _client
          .from('pantry_items')
          .select('id, name, category, quantity, low_stock_threshold, unit, expires_at')
          .order('expires_at', ascending: true);

      if (!mounted) return;
      setState(() => _items = List<Map<String, dynamic>>.from(rows as List));
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Database error: ${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed to load pantry: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addItem() async {
    final name = _nameCtrl.text.trim();
    final uid = _client.auth.currentUser?.id;
    if (name.isEmpty || uid == null) return;

    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 1;
    final threshold = double.tryParse(_thresholdCtrl.text.trim()) ?? 1;

    try {
      await _client.from('pantry_items').insert({
        'user_id': uid,
        'name': name,
        'quantity': qty,
        'low_stock_threshold': threshold,
        'expires_at': _expiresAt?.toIso8601String().split('T').first,
      });
      _nameCtrl.clear();
      _qtyCtrl.text = '1';
      _thresholdCtrl.text = '1';
      setState(() => _expiresAt = null);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not add pantry item: $e');
    }
  }

  Future<void> _adjustQty(Map<String, dynamic> item, double delta) async {
    final current = (item['quantity'] as num?)?.toDouble() ?? 0;
    final next = (current + delta).clamp(0, 9999).toDouble();
    await _client
        .from('pantry_items')
        .update({'quantity': next, 'updated_at': DateTime.now().toIso8601String()})
        .eq('id', item['id'] as String);
    await _load();
  }

  Future<void> _addToShoppingList(Map<String, dynamic> item) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;

    try {
      final lists = await _client
          .from('shopping_lists')
          .select('id')
          .order('created_at', ascending: true)
          .limit(1);

      String listId;
      if ((lists as List).isEmpty) {
        final created = await _client
            .from('shopping_lists')
            .insert({'name': 'Weekly Groceries', 'owner_id': uid})
            .select('id')
            .single();
        listId = created['id'] as String;
      } else {
        listId = lists.first['id'] as String;
      }

      await _client.from('shopping_list_items').insert({
        'list_id': listId,
        'custom_name': item['name'],
        'category': item['category'] ?? 'Pantry',
        'quantity': 1,
      });

      if (!mounted) return;
      setState(() => _info = 'Added "${item['name']}" to your shopping list.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not add to shopping list: $e');
    }
  }

  bool _isExpiringSoon(String? expiresAtStr) {
    if (expiresAtStr == null) return false;
    final exp = DateTime.tryParse(expiresAtStr);
    if (exp == null) return false;
    return exp.difference(DateTime.now()).inDays <= 3;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          if (_info != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_info!, style: const TextStyle(color: Colors.green)),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Add Pantry Item', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Item name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _qtyCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Qty',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _thresholdCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Low-stock alert',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: DateTime.now().add(const Duration(days: 7)),
                              firstDate: DateTime.now().subtract(const Duration(days: 1)),
                              lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
                            );
                            if (picked != null) setState(() => _expiresAt = picked);
                          },
                          icon: const Icon(Icons.event),
                          label: Text(
                            _expiresAt == null
                                ? 'Expiry Date (optional)'
                                : _expiresAt!.toIso8601String().split('T').first,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: _addItem,
                        icon: const Icon(Icons.add),
                        label: const Text('Add'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('No pantry items tracked yet.')),
            )
          else
            ..._items.map((item) {
              final qty = (item['quantity'] as num?)?.toDouble() ?? 0;
              final threshold = (item['low_stock_threshold'] as num?)?.toDouble() ?? 1;
              final isLow = qty <= threshold;
              final expStr = item['expires_at']?.toString();
              final expSoon = _isExpiringSoon(expStr);

              return Card(
                child: ListTile(
                  title: Text(item['name']?.toString() ?? ''),
                  subtitle: Text(
                    'Qty: $qty ${item['unit'] ?? ''}'
                    '${expStr != null ? ' • Expires: $expStr' : ''}'
                    '${isLow ? ' • LOW STOCK' : ''}'
                    '${expSoon ? ' • EXPIRING SOON' : ''}',
                    style: TextStyle(
                      color: (isLow || expSoon) ? Colors.orange.shade800 : null,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => _adjustQty(item, -1),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: () => _adjustQty(item, 1),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add_shopping_cart),
                        tooltip: 'Add to shopping list',
                        onPressed: () => _addToShoppingList(item),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
