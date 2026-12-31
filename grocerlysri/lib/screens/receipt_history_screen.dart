import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Displays past uploaded receipts for the current user, lets them edit
/// line-item `quantity`, `unit_size`, and `line_total`, and retry failed OCR.
class ReceiptHistoryScreen extends StatefulWidget {
  const ReceiptHistoryScreen({super.key});

  @override
  State<ReceiptHistoryScreen> createState() => _ReceiptHistoryScreenState();
}

class _ReceiptHistoryScreenState extends State<ReceiptHistoryScreen> {
  final _client = Supabase.instance.client;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _receipts = [];

  @override
  void initState() {
    super.initState();
    _loadReceipts();
  }

  Future<void> _loadReceipts() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _client
          .from('receipts')
          .select(
            'id, purchased_at, total_amount, ocr_status, image_url, '
            'stores(name, branch_name), '
            'receipt_items(id, raw_text, quantity, unit_size, line_total, unit_price)',
          )
          .order('created_at', ascending: false);

      if (!mounted) return;
      setState(() => _receipts = List<Map<String, dynamic>>.from(res as List));
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Database error (${e.code ?? 'RLS'}): ${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed to load receipts: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _retryOcr(Map<String, dynamic> receipt) async {
    final imageUrl = receipt['image_url'] as String?;
    if (imageUrl == null || imageUrl.isEmpty) {
      setState(() => _error = 'Cannot retry OCR: receipt has no image_url.');
      return;
    }
    try {
      final res = await _client.functions.invoke(
        'parse-receipt',
        body: {'storage_path': imageUrl},
      );
      if (res.status != 200) {
        throw Exception('parse-receipt failed (${res.status}): ${res.data}');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('OCR retry completed.')),
      );
      await _loadReceipts();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'OCR retry failed: $e');
    }
  }

  Future<void> _editLineItem(Map<String, dynamic> item) async {
    final qtyCtrl = TextEditingController(text: '${item['quantity'] ?? 1}');
    final unitSizeCtrl = TextEditingController(text: '${item['unit_size'] ?? ''}');
    final totalCtrl = TextEditingController(text: '${item['line_total'] ?? 0}');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit "${item['raw_text']}"'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qtyCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Quantity'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: unitSizeCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Unit Size (optional)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: totalCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Line Total (\$)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved != true) {
      qtyCtrl.dispose();
      unitSizeCtrl.dispose();
      totalCtrl.dispose();
      return;
    }

    try {
      final qty = double.tryParse(qtyCtrl.text.trim()) ?? 1.0;
      final unitSize = double.tryParse(unitSizeCtrl.text.trim());
      final lineTotal = double.tryParse(totalCtrl.text.trim()) ?? 0.0;
      final divisor = (unitSize != null && unitSize > 0)
          ? unitSize * (qty > 0 ? qty : 1.0)
          : (qty > 0 ? qty : 1.0);

      await _client.from('receipt_items').update({
        'quantity': qty,
        'unit_size': unitSize,
        'line_total': lineTotal,
        'unit_price': lineTotal / divisor,
      }).eq('id', item['id']);

      if (!mounted) return;
      await _loadReceipts();
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Update failed (${e.code ?? 'RLS'}): ${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Update failed: $e');
    } finally {
      qtyCtrl.dispose();
      unitSizeCtrl.dispose();
      totalCtrl.dispose();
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
                onPressed: _loadReceipts,
                child: const Text('Retry'),
              ),
            ],
          ),
        Expanded(
          child: _receipts.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('No receipts uploaded yet.'),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _loadReceipts,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Refresh'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadReceipts,
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _receipts.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final r = _receipts[index];
                      final store = r['stores'] as Map<String, dynamic>?;
                      final items = List<Map<String, dynamic>>.from(
                        (r['receipt_items'] as List?) ?? const [],
                      );
                      final status = r['ocr_status']?.toString() ?? 'pending';
                      final storeName = store?['name']?.toString() ?? 'Unknown Store';

                      return Card(
                        child: ExpansionTile(
                          title: Text('$storeName — \$${r['total_amount']}'),
                          subtitle: Text('${r['purchased_at']} • Status: $status'),
                          trailing: status == 'failed'
                              ? TextButton.icon(
                                  onPressed: () => _retryOcr(r),
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Retry OCR'),
                                )
                              : null,
                          children: items.isEmpty
                              ? [
                                  const ListTile(
                                    title: Text('No line items extracted.'),
                                  ),
                                ]
                              : items
                                  .map(
                                    (item) => ListTile(
                                      dense: true,
                                      title: Text(item['raw_text']?.toString() ?? ''),
                                      subtitle: Text(
                                        'Qty: ${item['quantity']} • Unit size: ${item['unit_size'] ?? '-'} • Total: \$${item['line_total']}',
                                      ),
                                      trailing: IconButton(
                                        icon: const Icon(Icons.edit, size: 18),
                                        tooltip: 'Edit line item',
                                        onPressed: () => _editLineItem(item),
                                      ),
                                    ),
                                  )
                                  .toList(),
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
