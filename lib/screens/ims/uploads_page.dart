import 'package:flutter/material.dart';

import '../../data.dart';
import '../../ims/files.dart';
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ims/xlsx.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'common.dart';
import 'links_page.dart' show findUnlinked;
import 'logs_page.dart' show whenText;

const uploadKinds = [
  'Bulk Create - Master SKUs',
  'Bulk Create - Bundles (Combos)',
  'Bulk Link Channel SKUs',
  'Update Inventory Stock',
  'SKU Shelf Mapping',
];

const _help = {
  'Bulk Create - Master SKUs':
      'Adds new master SKUs and updates old ones. Empty cells change nothing.',
  'Bulk Create - Bundles (Combos)':
      'One row for each part. Repeat the bundle SKU for the next part.',
  'Bulk Link Channel SKUs':
      'Write the master SKU next to each channel SKU. Empty rows are skipped.',
  'Update Inventory Stock':
      'Fill only the Quantity column. Rows without quantity are not touched.',
  'SKU Shelf Mapping': 'Write the shelf next to each master SKU.',
};

/// What an uploaded sheet will do, shown before saving.
class _Ready {
  _Ready(this.file, this.lines, this.errors, this.save, {this.changes});
  final String file;
  final List<String> lines;
  final List<Change>? changes;
  final List<String> errors;
  final Future<void> Function() save;
  int get count => changes?.length ?? lines.length;
}

class UploadsPage extends StatefulWidget {
  const UploadsPage(this.d, this.kind, {super.key});
  final ImsData d;
  final String kind;

  @override
  State<UploadsPage> createState() => _UploadsPageState();
}

class _UploadsPageState extends State<UploadsPage> {
  _Ready? _ready;
  AdjType _type = AdjType.add;
  String? _rawName;
  List<List<String>>? _raw;

  bool get _isStock => widget.kind == 'Update Inventory Stock';

  /// Header + rows. [filled] adds what is in the app now.
  Future<List<List<Object?>>> _sheet(bool filled) async {
    final d = widget.d;
    switch (widget.kind) {
      case 'Bulk Create - Master SKUs':
        return [
          [
            'Master SKU', 'Name', 'Category', 'Contents', 'Cost', 'Low Stock',
            'Shelf', for (final f in detailFields) f.$2, 'Status'
          ],
          if (filled)
            for (final m in d.items)
              if (!m.isBundle)
                [
                  m.code, m.name, m.category, m.contents, m.cost, m.low,
                  m.shelf, for (final f in detailFields) m.info[f.$1],
                  m.active ? 'Active' : 'Inactive'
                ],
        ];
      case 'Bulk Create - Bundles (Combos)':
        return [
          ['Bundle SKU', 'Bundle Name', 'Packed Kit', 'Master SKU', 'Quantity'],
          if (filled)
            for (final m in d.items)
              for (final p in m.parts.entries)
                [m.code, m.name, m.kit ? 'Yes' : 'No', p.key, p.value],
        ];
      case 'Bulk Link Channel SKUs':
        return [
          ['Channel SKU', 'Account', 'Master SKU', 'Title'],
          if (filled) ...[
            for (final r in await findUnlinked(d)) [r.sku, r.account, '', ''],
            for (final l in d.links) [l.sku, l.account, l.master, l.title],
          ],
        ];
      case 'SKU Shelf Mapping':
        return [
          ['Master SKU', 'Name', 'Shelf'],
          if (filled)
            for (final m in d.items)
              if (!m.isBundle || m.kit) [m.code, m.name, m.shelf],
        ];
      default:
        return [
          [
            'Master SKU', 'Name', 'Current Stock', 'Adjustment Type',
            'Shelf', 'Quantity', 'Inventory Type', 'Comments'
          ],
          if (filled)
            for (final m in d.items)
              if (m.active && (!m.isBundle || m.kit))
                [
                  m.code, m.name, m.counted ? m.good : '', _type.label,
                  m.homeShelf, '', 'Good', ''
                ],
        ];
    }
  }

  Future<void> _pick() async {
    final f = await pickSheet();
    if (f == null) return;
    final List<List<String>> data;
    try {
      data = readSheet(f.$2);
    } catch (e) {
      if (mounted) {
        setState(() => _ready = _Ready(
            f.$1,
            const [],
            ['Could not read this file. ${e is FormatException ? e.message : 'Use .xlsx or .csv'}'],
            () async {}));
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _rawName = f.$1;
      _raw = data;
      _ready = _read(f.$1, data);
    });
  }

  _Ready _read(String file, List<List<String>> data) {
    final d = widget.d;
    switch (widget.kind) {
      case 'Bulk Create - Master SKUs':
        final (docs, errors) = readMskuSheet(data, d.all);
        return _Ready(
            file,
            [
              for (final e in docs.entries)
                '${d.all.containsKey(e.key) ? 'Update' : 'New'}: ${e.key}'
            ],
            errors, () async {
          await ensureNames('categories',
              docs.values.map((x) => s(x['category'])), d.categories.keys);
          await ensureNames(
              'shelves', docs.values.map((x) => s(x['shelf'])), d.shelves);
          await saveMasters(docs);
        });
      case 'Bulk Create - Bundles (Combos)':
        final (docs, errors) = readBundleSheet(data, d.all);
        return _Ready(
            file,
            [
              for (final e in docs.entries)
                '${d.all.containsKey(e.key) ? 'Update' : 'New'}: ${e.key} = '
                    '${(e.value['parts'] as Map).entries.map((p) => '${p.value} × ${p.key}').join(' + ')}'
            ],
            errors,
            () => saveMasters(docs));
      case 'Bulk Link Channel SKUs':
        final (rows, errors) =
            readLinkSheet(data, d.all.keys, d.accounts);
        final now = {
          for (final l in d.links) '${l.account}|${l.sku}'.toLowerCase(): l.master
        };
        final fresh = rows
            .where((r) =>
                now['${r.account}|${r.sku}'.toLowerCase()] != r.master)
            .toList();
        return _Ready(
            file,
            [for (final r in fresh) '${r.sku} (${r.account}) → ${r.master}'],
            errors,
            () => saveLinks(fresh, d));
      case 'SKU Shelf Mapping':
        final (map, errors) =
            readShelfSheet(data, d.all.keys, shelves: d.shelves);
        map.removeWhere((k, v) => d.all[k]!.shelf == v);
        return _Ready(
            file,
            [for (final e in map.entries) '${e.key} → ${e.value}'],
            errors, () async {
          await ensureNames('shelves', map.values, d.shelves);
          await saveMasters({
            for (final e in map.entries) e.key: {'shelf': e.value}
          });
        });
      default:
        final (entries, errors) =
            readStockSheet(data, d.all, _type, shelves: d.shelves);
        final plan = planEntries(entries, d.all);
        return _Ready(file, const [], [...errors, ...plan.errors], () async {
          await ensureNames(
              'shelves', plan.changes.map((c) => c.shelf), d.shelves);
          await saveChanges(plan.changes, 'Excel: $file');
        }, changes: plan.changes);
    }
  }

  Future<void> _save(_Ready r) async {
    // Read again, so the numbers match the stock at this moment.
    final now = _raw == null ? r : _read(_rawName!, _raw!);
    await now.save();
    await logUpload(widget.kind, now.file, now.count, now.errors);
    if (!mounted) return;
    toast(context, '${now.count} saved from ${now.file}');
    setState(() {
      _ready = null;
      _raw = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _ready == null || _raw == null
        ? _ready
        : _read(_rawName!, _raw!);
    final slug = normKey(widget.kind);
    return ListView(padding: const EdgeInsets.all(16), children: [
      AppCard(
        title: widget.kind,
        subtitle: _help[widget.kind],
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_isStock) ...[
            Drop<AdjType>(
                width: 280,
                label: 'If the Type column is empty',
                value: _type,
                items: {
                  for (final t in [AdjType.add, AdjType.remove, AdjType.replace])
                    t: t.label
                },
                onChanged: (v) => setState(() => _type = v)),
            const SizedBox(height: 12),
          ],
          Wrap(spacing: 8, runSpacing: 8, children: [
            BusyButton(
                label: 'Download filled sheet',
                icon: Icons.download,
                outlined: true,
                onPressed: () async {
                  final rows = await _sheet(true);
                  if (context.mounted) {
                    await giveSheet(context, '$slug-${today()}.xlsx', rows);
                  }
                }),
            BusyButton(
                label: 'Blank sheet',
                icon: Icons.description_outlined,
                outlined: true,
                onPressed: () async {
                  final rows = await _sheet(false);
                  if (context.mounted) {
                    await giveSheet(context, '$slug-blank.xlsx', rows);
                  }
                }),
            BusyButton(
                label: 'Upload Excel / CSV',
                icon: Icons.upload_file,
                onPressed: _pick),
          ]),
        ]),
      ),
      if (r != null) ...[
        const SizedBox(height: 12),
        AppCard(
          title: 'Check before saving',
          subtitle: '${r.file} · ${r.count} to save · '
              '${r.errors.length} error${r.errors.length == 1 ? '' : 's'}',
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (r.changes != null) ChangeTable(r.changes!),
            for (final l in r.lines.take(200))
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(l)),
            if (r.lines.length > 200)
              Text('… and ${r.lines.length - 200} more', style: mutedSmall),
            if (r.count == 0 && r.errors.isEmpty)
              const Text('Nothing to change. Everything is already the same.'),
            ErrorBox(r.errors),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              BusyButton(
                  label: 'Save ${r.count}',
                  onPressed: r.count == 0 ? null : () => _save(r)),
              if (r.errors.isNotEmpty)
                BusyButton(
                    label: 'Errors sheet',
                    icon: Icons.download,
                    outlined: true,
                    onPressed: () => giveSheet(
                        context, '$slug-errors.xlsx', [
                      ['Error'],
                      for (final e in r.errors) [e]
                    ])),
              TextButton(
                  onPressed: () => setState(() {
                        _ready = null;
                        _raw = null;
                      }),
                  child: const Text('Cancel')),
            ]),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      AppCard(
        title: 'Recent uploads',
        child: SizedBox(
          height: 260,
          child: QueryList(
            query: col('imsUploads').orderBy('at', descending: true).limit(100),
            builder: (context, docs) {
              final list = docs
                  .map((x) => x.data())
                  .where((x) => x['kind'] == widget.kind)
                  .toList();
              if (list.isEmpty) return const EmptyNote('No upload yet.');
              return ListView(children: [
                for (final u in list)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s(u['file'])),
                    subtitle: Text('${whenText(u['at'])} · ${s(u['by'])}'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Pill(
                          '${s(u['saved'])} saved, ${s(u['errors'])} errors',
                          n(u['errors']) > 0
                              ? AppColors.amber
                              : AppColors.green),
                      if (u['errorLines'] is List &&
                          (u['errorLines'] as List).isNotEmpty)
                        IconButton(
                            tooltip: 'Error file',
                            icon: const Icon(Icons.download),
                            onPressed: () => giveSheet(
                                    context, '$slug-errors.xlsx', [
                                  ['Error'],
                                  for (final e in u['errorLines'] as List)
                                    ['$e'],
                                ])),
                    ]),
                  ),
              ]);
            },
          ),
        ),
      ),
    ]);
  }
}
