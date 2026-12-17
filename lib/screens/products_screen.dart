import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../widgets.dart';
import 'master_screen.dart';
import 'tasks_screen.dart' show AccountFilter;

List<FieldSpec> productFields(List<String> accounts) => [
      const FieldSpec('sku', 'SKU', required: true),
      const FieldSpec('name', 'Product name'),
      FieldSpec('account', 'Account',
          type: FieldType.choice, options: [allAccounts, ...accounts]),
      const FieldSpec('cost', 'Cost per piece (₹)', type: FieldType.number),
      const FieldSpec('packing', 'Packing per order (₹)',
          type: FieldType.number),
      const FieldSpec('price', 'Payout / selling price per piece (₹)',
          type: FieldType.number),
      const FieldSpec('stock', 'Stock (pieces)', type: FieldType.number),
      const FieldSpec('lowStock', 'Warn when stock is at or below',
          type: FieldType.number),
    ];

Future<void> addOrEditProduct(BuildContext context, List<String> accounts,
    {Doc? doc}) async {
  final out = await showRecordForm(
    context,
    title: doc == null ? 'New product' : 'Edit product',
    fields: productFields(accounts),
    initial: doc?.data() ?? {'lowStock': 5},
    onDelete: doc == null ? null : () => doc.reference.delete(),
  );
  if (out == null) return;
  if (doc == null) {
    await col('products')
        .add({...out, 'createdAt': FieldValue.serverTimestamp()});
  } else {
    await doc.reference.update(out);
  }
}

bool isLowStock(Map<String, dynamic> p) =>
    p['stock'] != null && n(p['stock']) <= n(p['lowStock']);

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  String _account = allAccounts;
  String _search = '';
  bool _lowOnly = false;

  @override
  Widget build(BuildContext context) {
    return AccountsBuilder(builder: (context, accounts) {
      return Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => addOrEditProduct(context, accounts),
          icon: const Icon(Icons.add),
          label: const Text('Product'),
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 240,
                  child: TextField(
                    decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search SKU or name',
                        isDense: true,
                        border: OutlineInputBorder()),
                    onChanged: (v) =>
                        setState(() => _search = v.trim().toLowerCase()),
                  ),
                ),
                AccountFilter(
                  accounts: accounts,
                  value: _account,
                  onChanged: (v) => setState(() => _account = v),
                ),
                ActionChip(
                  avatar: const Icon(Icons.account_tree_outlined, size: 18),
                  label: const Text('Master SKUs'),
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const MasterScreen())),
                ),
                FilterChip(
                  label: const Text('Low stock only'),
                  selected: _lowOnly,
                  onSelected: (v) => setState(() => _lowOnly = v),
                ),
              ],
            ),
          ),
          Expanded(
            child: QueryList(
              query: col('products').orderBy('sku'),
              builder: (context, docs) {
                final list = docs.where((d) {
                  final p = d.data();
                  if (_account != allAccounts && s(p['account']) != _account) {
                    return false;
                  }
                  if (_lowOnly && !isLowStock(p)) return false;
                  if (_search.isNotEmpty &&
                      !'${s(p['sku'])} ${s(p['name'])}'
                          .toLowerCase()
                          .contains(_search)) {
                    return false;
                  }
                  return true;
                }).toList();
                if (list.isEmpty) {
                  return const Center(child: Text('No products here.'));
                }
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: list.length,
                  itemBuilder: (context, i) => _tile(context, list[i], accounts),
                );
              },
            ),
          ),
        ]),
      );
    });
  }

  Widget _tile(BuildContext context, Doc d, List<String> accounts) {
    final p = d.data();
    final low = isLowStock(p);
    final hasCost = p['cost'] != null;
    final hasPrice = p['price'] != null;
    final perPiece = n(p['price']) - n(p['cost']) - n(p['packing']);
    final details = [
      s(p['account']),
      hasCost ? 'Cost ${rs(n(p['cost']))}' : 'Cost not set',
      if (hasPrice) 'Payout ${rs(n(p['price']))}',
      if (hasCost && hasPrice)
        '${perPiece >= 0 ? 'Profit' : 'Loss'} ${rs(perPiece)}/piece',
    ].join(' · ');
    return ListTile(
      title: Text('${s(p['sku'])}  ${s(p['name'])}'),
      subtitle: Text(details),
      onTap: () => addOrEditProduct(context, accounts, doc: d),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Stock -1',
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: () =>
                d.reference.update({'stock': FieldValue.increment(-1)}),
          ),
          SizedBox(
            width: 56,
            child: Text(
              p['stock'] == null ? '–' : n(p['stock']).toStringAsFixed(0),
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: low ? Colors.red : null),
            ),
          ),
          IconButton(
            tooltip: 'Stock +1',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () =>
                d.reference.update({'stock': FieldValue.increment(1)}),
          ),
        ],
      ),
    );
  }
}
