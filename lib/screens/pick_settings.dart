import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../ims/logic.dart';
import '../widgets.dart';
import 'process_screen.dart' show pickList;

/// Extra columns a pick list can have, and how it can be sorted.
const pickColumns = {
  'name': 'Product name',
  'shelf': 'Shelf',
  'color': 'Color',
  'size': 'Size',
  'brand': 'Brand',
  'extra': 'Additional info',
};
const pickSorts = {'qty': 'Pieces', 'sku': 'SKU', 'shelf': 'Shelf'};

/// The pick list as sheet rows. [productOf] finds the product of an SKU.
List<List<Object?>> pickRows(
    List<Map<String, dynamic>> orders,
    Msku? Function(String sku) productOf,
    List<String> columns,
    String sort) {
  String value(Msku? m, String key) => m == null
      ? ''
      : switch (key) {
          'name' => m.name,
          'shelf' => m.shelf,
          _ => m.info[key] ?? '',
        };
  final rows = [
    for (final (sku, qty, count) in pickList(orders))
      (sku, qty, count, productOf(sku))
  ];
  if (sort == 'sku') {
    rows.sort((a, b) => a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
  } else if (sort == 'shelf') {
    rows.sort((a, b) => value(a.$4, 'shelf').compareTo(value(b.$4, 'shelf')));
  }
  return [
    [
      'SKU', 'Pieces', 'Orders',
      for (final c in columns) pickColumns[c],
    ],
    for (final (sku, qty, count, m) in rows)
      [sku, qty, count, for (final c in columns) value(m, c)],
  ];
}

Future<(List<String>, String)> _settings() async {
  final m = (await col('settings').doc('picklist').get()).data();
  return (
    [
      for (final c in (m?['columns'] as List?) ?? const ['name', 'shelf'])
        if (pickColumns.containsKey(c)) '$c'
    ],
    pickSorts.containsKey(m?['sort']) ? '${m!['sort']}' : 'qty'
  );
}

/// Downloads the pick list of these orders with the chosen columns.
Future<void> givePickList(
    BuildContext context, List<Map<String, dynamic>> orders) async {
  try {
    final (columns, sort) = await _settings();
    final masters = {
      for (final d in (await col('masterSkus').get()).docs)
        d.id: Msku.fromMap(d.id, d.data())
    };
    final links = <String, String>{
      for (final d in (await col('listingMap').get()).docs)
        if (s(d.data()['master']).isNotEmpty)
          s(d.data()['sku']).toLowerCase(): s(d.data()['master'])
    };
    Msku? productOf(String sku) {
      final code = links[sku.trim().toLowerCase()] ??
          findCode(sku.trim(), masters.keys);
      return code == null ? null : masters[code];
    }

    if (!context.mounted) return;
    await giveSheet(context, 'pick-list-${today()}.xlsx',
        pickRows(orders, productOf, columns, sort));
  } catch (e) {
    if (context.mounted) toast(context, 'Pick list not made: $e');
  }
}

Future<void> editPickSettings(BuildContext context) async {
  var (columns, sort) = await _settings();
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, set) => AlertDialog(
        title: const Text('Pick list columns'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final e in pickColumns.entries)
                CheckboxListTile(
                  dense: true,
                  title: Text(e.value),
                  value: columns.contains(e.key),
                  onChanged: (v) => set(() => v == true
                      ? columns.add(e.key)
                      : columns.remove(e.key)),
                ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                const Text('Sort by'),
                for (final e in pickSorts.entries)
                  ChoiceChip(
                      label: Text(e.value),
                      selected: sort == e.key,
                      onSelected: (_) => set(() => sort = e.key)),
              ]),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  await col('settings').doc('picklist').set({'columns': columns, 'sort': sort});
}
