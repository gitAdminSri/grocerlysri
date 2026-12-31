import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Interactive Shopping List with aisle/category grouping, check-off,
/// and Household sharing.
class ShoppingListScreen extends StatefulWidget {
  const ShoppingListScreen({super.key});

  @override
  State<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends State<ShoppingListScreen> {
  final _client = Supabase.instance.client;
  final _itemCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _inviteCtrl = TextEditingController();
  final _householdNameCtrl = TextEditingController();

  String _selectedCategory = 'Produce';
  static const _categories = [
    'Produce',
    'Dairy',
    'Meat & Seafood',
    'Bakery',
    'Pantry',
    'Frozen',
    'Beverages',
    'Other',
  ];

  bool _loading = true;
  String? _error;
  String? _activeListId;
  String? _activeHouseholdId;
  String? _activeInviteCode;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _itemCtrl.dispose();
    _qtyCtrl.dispose();
    _inviteCtrl.dispose();
    _householdNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final uid = _client.auth.currentUser?.id;
      if (uid == null) return;

      // Load or create default shopping list
      final lists = await _client
          .from('shopping_lists')
          .select('id, name, household_id')
          .order('created_at', ascending: true)
          .limit(1);

      String listId;
      String? householdId;
      if ((lists as List).isEmpty) {
        final created = await _client
            .from('shopping_lists')
            .insert({'name': 'Weekly Groceries', 'owner_id': uid})
            .select('id, household_id')
            .single();
        listId = created['id'] as String;
        householdId = created['household_id'] as String?;
      } else {
        listId = lists.first['id'] as String;
        householdId = lists.first['household_id'] as String?;
      }

      String? inviteCode;
      if (householdId != null) {
        final hh = await _client
            .from('households')
            .select('invite_code')
            .eq('id', householdId)
            .maybeSingle();
        inviteCode = hh?['invite_code']?.toString();
      }

      final rows = await _client
          .from('shopping_list_items')
          .select('id, custom_name, category, quantity, unit, is_checked')
          .eq('list_id', listId)
          .order('is_checked', ascending: true)
          .order('category', ascending: true);

      if (!mounted) return;
      setState(() {
        _activeListId = listId;
        _activeHouseholdId = householdId;
        _activeInviteCode = inviteCode;
        _items = List<Map<String, dynamic>>.from(rows as List);
      });
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Database error: ${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed to load shopping list: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addItem() async {
    final name = _itemCtrl.text.trim();
    final listId = _activeListId;
    if (name.isEmpty || listId == null) return;
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 1;

    try {
      await _client.from('shopping_list_items').insert({
        'list_id': listId,
        'custom_name': name,
        'category': _selectedCategory,
        'quantity': qty,
      });
      _itemCtrl.clear();
      _qtyCtrl.text = '1';
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not add item: $e');
    }
  }

  Future<void> _toggleChecked(Map<String, dynamic> item) async {
    final next = !(item['is_checked'] as bool? ?? false);
    await _client
        .from('shopping_list_items')
        .update({'is_checked': next})
        .eq('id', item['id'] as String);
    await _load();
  }

  Future<void> _deleteItem(String id) async {
    await _client.from('shopping_list_items').delete().eq('id', id);
    await _load();
  }

  Future<void> _createHousehold() async {
    final name = _householdNameCtrl.text.trim();
    final uid = _client.auth.currentUser?.id;
    final listId = _activeListId;
    if (name.isEmpty || uid == null || listId == null) return;

    try {
      final hh = await _client
          .from('households')
          .insert({'name': name, 'created_by': uid})
          .select('id, invite_code')
          .single();
      await _client.from('household_members').insert({
        'household_id': hh['id'],
        'user_id': uid,
        'role': 'owner',
      });
      await _client
          .from('shopping_lists')
          .update({'household_id': hh['id']})
          .eq('id', listId);
      _householdNameCtrl.clear();
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Household creation failed: $e');
    }
  }

  Future<void> _joinHousehold() async {
    final code = _inviteCtrl.text.trim();
    final uid = _client.auth.currentUser?.id;
    if (code.isEmpty || uid == null) return;

    try {
      final hh = await _client
          .from('households')
          .select('id')
          .eq('invite_code', code)
          .maybeSingle();
      if (hh == null) {
        setState(() => _error = 'No household found for code "$code".');
        return;
      }
      await _client.from('household_members').upsert({
        'household_id': hh['id'],
        'user_id': uid,
        'role': 'member',
      });
      _inviteCtrl.clear();
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not join household: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    // Group items by category/aisle
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final item in _items) {
      final cat = item['category']?.toString() ?? 'Other';
      grouped.putIfAbsent(cat, () => []).add(item);
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Add Item', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _itemCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Item name',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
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
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _selectedCategory,
                          decoration: const InputDecoration(
                            labelText: 'Aisle / Category',
                            border: OutlineInputBorder(),
                          ),
                          items: _categories
                              .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _selectedCategory = v);
                          },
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
          if (grouped.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Your shopping list is empty.')),
            )
          else
            ...grouped.entries.map((entry) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      entry.key,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: Colors.green.shade800,
                          ),
                    ),
                  ),
                  ...entry.value.map((item) {
                    final checked = item['is_checked'] as bool? ?? false;
                    return CheckboxListTile(
                      value: checked,
                      onChanged: (_) => _toggleChecked(item),
                      title: Text(
                        item['custom_name']?.toString() ?? '',
                        style: TextStyle(
                          decoration: checked ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      subtitle: Text('Qty: ${item['quantity']} ${item['unit'] ?? ''}'),
                      secondary: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _deleteItem(item['id'] as String),
                      ),
                    );
                  }),
                ],
              );
            }),
          const Divider(height: 32),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Household Sharing',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (_activeHouseholdId != null)
                    Text('Shared with household • Invite code: ${_activeInviteCode ?? '—'}')
                  else ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _householdNameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'New household name',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: _createHousehold,
                          child: const Text('Create'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _inviteCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Invite code',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: _joinHousehold,
                          child: const Text('Join'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
