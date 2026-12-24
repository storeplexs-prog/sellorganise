import 'package:flutter/material.dart';

import '../../ims/files.dart';
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'common.dart';

/// Active SKUs that are at or under their alert level.
class LowStockPage extends StatelessWidget {
  const LowStockPage(this.d, {super.key, required this.go});
  final ImsData d;
  final ValueChanged<String> go;

  @override
  Widget build(BuildContext context) {
    final list = [
      for (final m in d.items)
        if (m.active && d.sellableOf(m) != null && (d.sellableOf(m)! <= 0 || d.isLow(m)))
          m
    ]..sort((a, b) => d.sellableOf(a)!.compareTo(d.sellableOf(b)!));
    if (list.isEmpty) {
      return const EmptyState('Nothing is running low.',
          icon: Icons.check_circle_outline);
    }
    return ListView(padding: const EdgeInsets.only(bottom: 40), children: [
      ToolBar(children: [
        FilledButton.icon(
            onPressed: () => go('Update Inventory'),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add inventory')),
        OutlinedButton.icon(
            onPressed: () => giveSheet(context, 'low-stock.xlsx', [
                  ['Master SKU', 'Name', 'Category', 'Available'],
                  for (final m in list)
                    [m.code, m.name, m.category, d.sellableOf(m)],
                ]),
            icon: const Icon(Icons.download, size: 18),
            label: const Text('Excel')),
      ]),
      for (final m in list)
        Card(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: ListTile(
            title: Text(m.code),
            subtitle: Text([m.name, m.category]
                .where((x) => x.isNotEmpty)
                .join(' · ')),
            trailing: Pill('${qtyText(d.sellableOf(m)!)} left',
                d.sellableOf(m)! <= 0 ? AppColors.red : AppColors.amber),
          ),
        ),
    ]);
  }
}
