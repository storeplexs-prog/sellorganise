import 'package:flutter/material.dart';

import '../../data.dart';
import '../../ims/files.dart';
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ims/xlsx.dart';
import '../../widgets.dart';
import 'common.dart';
import '../../bulk.dart';
import '../../trash.dart';

class CategoriesPage extends StatefulWidget {
  const CategoriesPage(this.d, {super.key});
  final ImsData d;

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  final _picked = <String>{};
  ImsData get d => widget.d;

  Future<bool> _bulkGst(List<String> rows) async {
    final out = await showRecordForm(context,
        title: 'GST for ${rows.length} categories',
        fields: const [FieldSpec('gst', 'GST %', type: FieldType.number)]);
    final v = out?['gst'];
    if (v is! num || v < 0) return false;
    await mergeDocs({
      for (final c in rows) col('categories').doc(c): {'name': c, 'gst': v}
    });
    return true;
  }

  Future<bool> _bulkDelete(List<String> rows) async {
    final free = [
      for (final c in rows)
        if (!d.items.any((m) => m.category == c)) c
    ];
    if (free.isEmpty) {
      toast(context, 'Products use these categories. Move them first');
      return false;
    }
    if (!await confirm(context,
        'Delete ${free.length} categories that no product uses?')) {
      return false;
    }
    await writeMany(free.map((c) => col('categories').doc(c)), null);
    return true;
  }

  Future<void> _upload() async {
    final f = await pickSheet();
    if (f == null) return;
    try {
      final rows = [
        for (final r in readSheet(f.$2).skip(1))
          if (r.isNotEmpty && validName(r[0].trim())) r
      ];
      await mergeDocs({
        for (final r in rows)
          col('categories').doc(r[0].trim()): {
            'name': r[0].trim(),
            if (r.length > 1 && num.tryParse(r[1].trim()) != null)
              'gst': num.parse(r[1].trim()),
          }
      });
      if (mounted) toast(context, '${rows.length} categories saved');
    } catch (e) {
      if (mounted) toast(context, 'Could not read the sheet: $e');
    }
  }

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
          : () => trashDocs([col('categories').doc(name)]),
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
        OutlinedButton.icon(
            onPressed: _upload,
            icon: const Icon(Icons.upload_file, size: 18),
            label: const Text('Bulk upload')),
        TextButton.icon(
            onPressed: () => giveSheet(context, 'categories.xlsx', [
                  ['Category', 'GST %'],
                  for (final c in names) [c, d.categories[c]],
                ]),
            icon: const Icon(Icons.download, size: 18),
            label: const Text('Sheet')),
      ]),
      BulkBar<String>(
        rows: names,
        keyOf: (c) => c,
        picked: _picked,
        onChanged: () => setState(() {}),
        actions: [
          BulkAction('Set GST', Icons.percent, _bulkGst),
          BulkAction('Delete', Icons.delete_outline, _bulkDelete),
        ],
      ),
      Expanded(
        child: names.isEmpty
            ? const EmptyNote('No category yet.')
            : ListView(
                padding: const EdgeInsets.only(top: 4, bottom: 40),
                children: [
                    for (final c in names)
                      Pickable(
                        id: c,
                        picked: _picked,
                        onChanged: () => setState(() {}),
                        child: RowCard(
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
                      )),
                  ]),
      ),
    ]);
  }
}
