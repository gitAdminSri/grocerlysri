import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Queue of unmapped `receipt_items` (`canonical_product_id IS NULL`) for the
/// current user, allowing mapping to existing or newly created `canonical_products`,
/// persisting `product_aliases`, and recording `price_observations`.
class AliasMappingScreen extends StatefulWidget {
  const AliasMappingScreen({super.key});

  @override
  State<AliasMappingScreen> createState() => _AliasMappingScreenState();
}

class _AliasMappingScreenState extends State<AliasMappingScreen> {
  final _client = Supabase.instance.client;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _unmappedItems = [];
  List<Map<String, dynamic>> _canonicalProducts = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final userId = _client.auth.currentUser?.id;
      if (userId == null) throw Exception('Not signed in.');

      final itemsRes = await _client
          .from('receipt_items')
          .select(
            'id, raw_text, quantity, unit_size, line_total, unit_price, '
            'receipts!inner(id, user_id, purchased_at, store_id, stores(id, name, branch_name))',
          )
          .isFilter('canonical_product_id', null)
          .eq('receipts.user_id', userId)
          .order('created_at', ascending: false);

      final productsRes = await _client
          .from('canonical_products')
          .select('id, name, category, standard_unit')
          .order('name', ascending: true);

      if (!mounted) return;
      setState(() {
        _unmappedItems = List<Map<String, dynamic>>.from(itemsRes as List);
        _canonicalProducts = List<Map<String, dynamic>>.from(productsRes as List);
      });
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Database error (${e.code ?? 'RLS'}): ${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed to load alias queue: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openMapDialog(Map<String, dynamic> item) async {
    final receipt = item['receipts'] as Map<String, dynamic>?;
    final store = receipt?['stores'] as Map<String, dynamic>?;
    final storeId = receipt?['store_id'] as String?;
    final purchasedAt = receipt?['purchased_at'] as String?;
    final rawText = (item['raw_text'] as String?) ?? '';
    final quantity = (item['quantity'] as num?)?.toDouble() ?? 1.0;
    final unitSize = (item['unit_size'] as num?)?.toDouble();
    final lineTotal = (item['line_total'] as num?)?.toDouble() ?? 0.0;

    String? selectedProductId =
        _canonicalProducts.isNotEmpty ? _canonicalProducts.first['id'] as String : null;
    bool createNew = _canonicalProducts.isEmpty;
    final nameCtrl = TextEditingController(text: rawText);
    final categoryCtrl = TextEditingController();
    String standardUnit = 'count';
    final unitSizeCtrl = TextEditingController(
      text: unitSize != null ? unitSize.toString() : '',
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Map "$rawText"'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (store != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Store: ${store['name']}${store['branch_name'] != null ? ' (${store['branch_name']})' : ''}',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Create new canonical product'),
                    value: createNew,
                    onChanged: (v) => setDialogState(() => createNew = v),
                  ),
                  if (!createNew) ...[
                    DropdownButtonFormField<String>(
                      initialValue: selectedProductId,
                      decoration: const InputDecoration(labelText: 'Canonical Product'),
                      items: _canonicalProducts
                          .map(
                            (p) => DropdownMenuItem<String>(
                              value: p['id'] as String,
                              child: Text('${p['name']} (${p['standard_unit']})'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setDialogState(() => selectedProductId = v),
                    ),
                  ] else ...[
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Product Name *'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: categoryCtrl,
                      decoration: const InputDecoration(labelText: 'Category (optional)'),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: standardUnit,
                      decoration: const InputDecoration(labelText: 'Standard Unit'),
                      items: const ['count', 'oz', 'lb', 'gal', 'l']
                          .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setDialogState(() => standardUnit = v);
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: unitSizeCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Default Unit Size (optional)',
                      hintText: 'e.g. 16 for 16 oz',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save Mapping'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) {
      nameCtrl.dispose();
      categoryCtrl.dispose();
      unitSizeCtrl.dispose();
      return;
    }

    try {
      String canonicalProductId;
      if (createNew) {
        final name = nameCtrl.text.trim();
        if (name.isEmpty) throw Exception('Product name is required.');
        final inserted = await _client
            .from('canonical_products')
            .insert({
              'name': name,
              if (categoryCtrl.text.trim().isNotEmpty)
                'category': categoryCtrl.text.trim(),
              'standard_unit': standardUnit,
            })
            .select('id')
            .single();
        canonicalProductId = inserted['id'] as String;
      } else {
        if (selectedProductId == null) {
          throw Exception('Please select a canonical product.');
        }
        canonicalProductId = selectedProductId!;
      }

      final parsedUnitSize = double.tryParse(unitSizeCtrl.text.trim());
      final effectiveUnitSize =
          (parsedUnitSize != null && parsedUnitSize > 0) ? parsedUnitSize : unitSize;
      final divisor = (effectiveUnitSize != null && effectiveUnitSize > 0)
          ? effectiveUnitSize * (quantity > 0 ? quantity : 1.0)
          : (quantity > 0 ? quantity : 1.0);
      final normalizedUnitPrice = lineTotal / divisor;

      await _client.from('product_aliases').upsert(
        {
          'store_id': storeId,
          'raw_receipt_text': rawText,
          'canonical_product_id': canonicalProductId,
          'default_unit_size': effectiveUnitSize,
        },
        onConflict: 'store_id,raw_receipt_text',
      );

      await _client.from('receipt_items').update({
        'canonical_product_id': canonicalProductId,
        'unit_price': normalizedUnitPrice,
      }).eq('id', item['id']);

      if (storeId != null) {
        await _client.from('price_observations').insert({
          'canonical_product_id': canonicalProductId,
          'store_id': storeId,
          'unit_price': normalizedUnitPrice,
          'source': 'receipt',
          'source_receipt_id': receipt?['id'],
          if (purchasedAt != null) 'observed_at': '${purchasedAt}T12:00:00Z',
        });
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Mapped "$rawText" successfully.')),
      );
      await _loadData();
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Save failed (${e.code ?? 'RLS'}): ${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Save failed: $e');
    } finally {
      nameCtrl.dispose();
      categoryCtrl.dispose();
      unitSizeCtrl.dispose();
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
                onPressed: _loadData,
                child: const Text('Retry'),
              ),
            ],
          ),
        Expanded(
          child: _unmappedItems.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_circle_outline, size: 48, color: Colors.green),
                      const SizedBox(height: 12),
                      const Text('All receipt items are mapped!'),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _loadData,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Refresh'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadData,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _unmappedItems.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = _unmappedItems[index];
                      final receipt = item['receipts'] as Map<String, dynamic>?;
                      final store = receipt?['stores'] as Map<String, dynamic>?;
                      final storeLabel = store != null
                          ? '${store['name']}${store['branch_name'] != null ? ' (${store['branch_name']})' : ''}'
                          : 'Unknown Store';
                      return Card(
                        child: ListTile(
                          title: Text(item['raw_text']?.toString() ?? 'Unnamed item'),
                          subtitle: Text(
                            '$storeLabel • Qty: ${item['quantity']} • Total: \$${item['line_total']}',
                          ),
                          trailing: ElevatedButton(
                            onPressed: () => _openMapDialog(item),
                            child: const Text('Map'),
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
