import 'package:flutter/material.dart';

import '../../data.dart' show rs;
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ui.dart';
import '../../widgets.dart';
import '../../photo.dart';
import 'common.dart';
import 'update_page.dart';
import '../../bulk.dart';
import '../../ims/files.dart';
import 'products_page.dart';
import 'scan_inventory.dart';

/// Inventory: every master SKU with its stock.
class InventoryPage extends StatefulWidget {
  const InventoryPage(this.d, {super.key, required this.go});
  final ImsData d;
  final ValueChanged<String> go;

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  String _tab = 'All';
  String _q = '';
  String _shelf = '';
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final items = d.items.where((m) => m.active).toList();
    bool test(Msku m, String tab) => switch (tab) {
          'Good' => m.good > 0,
          'Unsellable' => m.bad > 0,
          'Low stock' => d.isLow(m) && (d.sellableOf(m) ?? 0) > 0,
          'Out of stock' =>
            d.sellableOf(m) != null && d.sellableOf(m)! <= 0,
          'Not counted' => d.sellableOf(m) == null,
          _ => true,
        };
    const tabs = [
      'All', 'Good', 'Unsellable', 'Low stock', 'Out of stock', 'Not counted'
    ];
    final list = items.where((m) {
      if (!test(m, _tab)) return false;
      if (_shelf.isNotEmpty && !m.inv.containsKey(_shelf)) return false;
      if (_q.isEmpty) return true;
      final links = d.linksOf[m.code] ?? const <ChannelLink>[];
      return '${m.code} ${m.name} ${m.category} ${links.map((l) => l.sku).join(' ')}'
          .toLowerCase()
          .contains(_q);
    }).toList();

    num pieces = 0, value = 0;
    for (final m in items) {
      pieces += m.good;
      value += m.good * (costOf(m, d.all) ?? 0);
    }

    final head = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: LayoutBuilder(builder: (_, box) {
          final n = box.maxWidth >= 760 ? 4 : 2;
          final w = (box.maxWidth - 10 * (n - 1)) / n;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            StatCard(
                width: w,
                label: 'Master SKUs',
                value: '${items.length}',
                icon: Icons.inventory_2_outlined),
            StatCard(
                width: w,
                label: 'Good pieces',
                value: qtyText(pieces),
                icon: Icons.warehouse_outlined,
                color: AppColors.blue),
            StatCard(
                width: w,
                label: 'Low / out of stock',
                value: '${items.where(d.isLow).length}',
                icon: Icons.trending_down,
                color: AppColors.red),
            StatCard(
                width: w,
                label: 'Stock value (cost)',
                value: rs(value),
                icon: Icons.currency_rupee,
                color: AppColors.violet),
          ]);
        }),
      ),
      ToolBar(children: [
        SearchBox(
            hint: 'Master or channel SKU',
            onChanged: (v) => setState(() => _q = v)),
        Drop<String>(
          width: 170,
          label: 'Shelf',
          value: _shelf,
          items: {'': 'All shelves', for (final s in d.shelves) s: s},
          onChanged: (v) => setState(() => _shelf = v),
        ),
        FilledButton.icon(
            onPressed: () => widget.go('Update Inventory'),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add inventory')),
        OutlinedButton.icon(
            onPressed: () => showDialog<void>(
                context: context, builder: (_) => ScanInventory(d)),
            icon: const Icon(Icons.qr_code_scanner, size: 18),
            label: const Text('Scan inventory')),
        OutlinedButton.icon(
            onPressed: () => widget.go('Update Inventory Stock'),
            icon: const Icon(Icons.upload_file, size: 18),
            label: const Text('Excel')),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: TabChips(
          tabs: {
            for (final t in tabs) t: items.where((m) => test(m, t)).length
          },
          value: _tab,
          onChanged: (v) => setState(() => _tab = v),
        ),
      ),
      BulkBar<Msku>(
        rows: list,
        keyOf: (m) => m.code,
        picked: _picked,
        onChanged: () => setState(() {}),
        actions: [
          BulkAction('Set category', Icons.category_outlined,
              (r) => bulkCategory(context, d, r)),
          BulkAction('Set shelf', Icons.shelves,
              (r) => bulkShelf(context, d, r)),
          BulkAction('Low stock alert', Icons.notifications_outlined,
              (r) => bulkLow(context, r)),
          BulkAction('Excel', Icons.download, (r) async {
            await giveSheet(context, 'inventory.xlsx', [
              ['Master SKU', 'Name', 'Category', 'Available', 'Unsellable', 'Total'],
              for (final m in r)
                [m.code, m.name, m.category, d.sellableOf(m), m.bad, m.good + m.bad],
            ]);
            return true;
          }),
        ],
      ),
    ]);

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 40),
      itemCount: list.isEmpty ? 2 : list.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) return head;
        if (list.isEmpty) return const EmptyNote('No master SKU here.');
        final m = list[i - 1];
        return Pickable(
            key: ValueKey(m.code),
            id: m.code,
            picked: _picked,
            onChanged: () => setState(() {}),
            child: _row(context, m));
      },
    );
  }

  Widget _row(BuildContext context, Msku m) {
    final d = widget.d;
    final can = d.sellableOf(m);
    final virtual = m.isBundle && !m.kit;
    final blocked = d.blocked[m.code] ?? 0;
    final made = virtual ? bundleStock(m, d.all, d.blocked) : null;
    String part(num? v) => v == null ? '–' : qtyText(v);
    // Items of a bundle that have no stock entry yet.
    final missing = [
      if (virtual)
        for (final p in m.parts.keys)
          if (!(d.all[p]?.counted ?? false)) p
    ];
    final color = can == null
        ? AppColors.muted
        : can <= 0
            ? AppColors.red
            : d.isLow(m)
                ? AppColors.amber
                : AppColors.green;
    return RowCard(
      leading: SkuPhoto(m.photo),
      title: m.code,
      subtitle: [
        if (m.name.isNotEmpty) m.name,
        if (m.category.isNotEmpty) m.category,
      ].join(' · '),
      under: Wrap(spacing: 6, runSpacing: 4, children: [
        if (m.isBundle)
          Pill(m.kit ? 'Packed kit' : 'Bundle', AppColors.violet),
        for (final s in (m.inv.keys.toList()..sort()))
          if (m.at(s, true) != 0 || m.at(s, false) != 0)
            Pill(
                '$s: ${qtyText(m.at(s, true))}'
                '${m.at(s, false) == 0 ? '' : ' + ${qtyText(m.at(s, false))} unsellable'}',
                AppColors.blue),
        if (missing.isNotEmpty)
          Pill('Add stock to ${missing.join(', ')}', AppColors.amber),
        if (virtual)
          Text(
              m.parts.entries.map((e) => '${e.value} × ${e.key}').join(' + '),
              style: mutedSmall),
      ]),
      right: [
        Figure('Available', can == null ? '–' : qtyText(can), color: color),
        Figure('Blocked', virtual ? part(made?.$2) : qtyText(blocked)),
        // Damaged pieces never make a bundle.
        Figure('Unsellable', virtual ? part(made == null ? null : 0) : qtyText(m.bad)),
        Figure('Total', virtual ? part(made?.$1) : qtyText(m.good + m.bad)),
        // A bundle has no stock of its own: it is made from its items.
        if (virtual)
          const Text('Auto from items', style: mutedSmall)
        else
          IconButton(
          tooltip: 'Update stock',
          icon: const Icon(Icons.edit_outlined, color: AppColors.primary),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (ctx) => Dialog(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: EntryForm(d,
                      code: m.code, onSaved: () => Navigator.pop(ctx)),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
