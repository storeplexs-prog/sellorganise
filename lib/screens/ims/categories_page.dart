import 'package:flutter/material.dart';

import '../../data.dart';
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../widgets.dart';
import 'common.dart';

class CategoriesPage extends StatelessWidget {
  const CategoriesPage(this.d, {super.key});
  final ImsData d;

  Future<void> _edit(BuildContext context, [String? name]) async {
    final used = name == null
        ? 0
        : d.items.where((m) => m.category == name).length;
    final out = await showRecordForm(
      context,
      title: name ?? 'New category',
      fields: [
        if (name == null) const FieldSpec('name', 'Name', required: true),
        const FieldSpec('gst', 'GST %', type: FieldType.number),
      ],
      initial: {'gst': name == null ? null : num.tryParse(d.categories[name]!)},
      onDelete: name == null || used > 0
          ? null
          : () => col('categories').doc(name).delete(),
    );
    if (out == null) return;
    final n0 = name ?? s(out['name']);
    try {
      if (!validName(n0)) throw 'name cannot have /';
      if (name == null && findCode(n0, d.categories.keys) != null) {
        throw '$n0 already exists';
      }
      await mergeDocs({
        col('categories').doc(n0): {'name': n0, 'gst': out['gst']}
      });
    } catch (e) {
      if (context.mounted) toast(context, 'Not saved: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = d.categories.keys.toList()..sort();
    return Column(children: [
      ToolBar(children: [
        FilledButton.icon(
            onPressed: () => _edit(context),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add category')),
      ]),
      Expanded(
        child: names.isEmpty
            ? const EmptyNote('No category yet.')
            : ListView(
                padding: const EdgeInsets.only(top: 4, bottom: 40),
                children: [
                    for (final c in names)
                      RowCard(
                        title: c,
                        onTap: () => _edit(context, c),
                        right: [
                          Figure(
                              'GST',
                              d.categories[c]!.isEmpty
                                  ? '–'
                                  : '${d.categories[c]}%'),
                          Figure('Products',
                              '${d.items.where((m) => m.category == c).length}'),
                        ],
                      ),
                  ]),
      ),
    ]);
  }
}
