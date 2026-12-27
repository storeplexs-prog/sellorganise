import 'package:flutter/material.dart';

import '../../data.dart' show rs;
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ims/shelf_labels.dart';
import '../../widgets.dart';
import '../../photo.dart';
import 'common.dart';
import '../../bulk.dart';

/// Products (single master SKUs) and Bundles.
class ProductsPage extends StatefulWidget {
  const ProductsPage(this.d,
      {super.key, required this.bundles, required this.go});
  final ImsData d;
  final bool bundles;
  final ValueChanged<String> go;

  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  late String _tab = widget.bundles ? 'Virtual bundles' : 'Active';
  String _q = '';
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final mine = d.items.where((m) => m.isBundle == widget.bundles).toList();
    bool test(Msku m, String t) => switch (t) {
          'Active' => m.active,
          'Inactive' => !m.active,
          'Virtual bundles' => m.active && !m.kit,
          _ => m.active && m.kit,
        };
    final tabs = widget.bundles
        ? ['Virtual bundles', 'Packed kits', 'Inactive']
        : ['Active', 'Inactive', 'Parent products'];
    // Parent SKU -> the products that carry it.
    final parents = <String, List<Msku>>{};
    for (final m in mine) {
      final p = '${m.info['parent'] ?? ''}'.trim();
      if (p.isNotEmpty) (parents[p] ??= []).add(m);
    }
    final list = mine
        .where((m) =>
            test(m, _tab) &&
            '${m.code} ${m.name} ${m.category} ${m.parts.keys.join(' ')}'
                .toLowerCase()
                .contains(_q))
        .toList();
    return Column(children: [
      ToolBar(children: [
        TabChips(
            tabs: {
              for (final t in tabs)
                t: t == 'Parent products'
                    ? parents.length
                    : mine.where((m) => test(m, t)).length
            },
            value: _tab,
            onChanged: (v) => setState(() => _tab = v)),
        SearchBox(
            hint: 'SKU, name or category',
            onChanged: (v) => setState(() => _q = v)),
        FilledButton.icon(
            onPressed: () => openMaster(context, d, bundle: widget.bundles),
            icon: const Icon(Icons.add, size: 18),
            label: Text(widget.bundles ? 'Add bundle' : 'Add product')),
        OutlinedButton.icon(
            onPressed: () => widget.go(widget.bundles
                ? 'Bulk Create - Bundles (Combos)'
                : 'Bulk Create - Master SKUs'),
            icon: const Icon(Icons.upload_file, size: 18),
            label: const Text('Excel')),
      ]),
      BulkBar<Msku>(
        rows: list,
        keyOf: (m) => m.code,
        picked: _picked,
        onChanged: () => setState(() {}),
        actions: [
          BulkAction('Set category', Icons.category_outlined,
              (r) => bulkCategory(context, d, r)),
          BulkAction('Low stock alert', Icons.notifications_outlined,
              (r) => bulkLow(context, r)),
          BulkAction(
              _tab == 'Inactive' ? 'Make active' : 'Make inactive',
              Icons.visibility_outlined, (r) async {
            await saveMasters(
                {for (final m in r) m.code: {'active': _tab == 'Inactive'}});
            return true;
          }),
          BulkAction('Barcodes', Icons.qr_code_2, (r) async {
            await productBarcodes(context, r);
            return false;
          }),
          BulkAction('Delete', Icons.delete_outline,
              (r) => bulkDeleteMasters(context, d, r)),
        ],
      ),
      Expanded(
        child: _tab == 'Parent products'
            ? (parents.isEmpty
                ? const EmptyNote(
                    'No parent yet. Give products a "Parent SKU" to group them.')
                : ListView(children: [
                    for (final e in parents.entries)
                      if ('${e.key} ${e.value.map((m) => m.code).join(' ')}'
                          .toLowerCase()
                          .contains(_q))
                        ExpansionTile(
                          title: Text(e.key),
                          subtitle: Text('${e.value.length} products'),
                          children: [
                            for (final m in e.value)
                              ListTile(
                                  dense: true,
                                  title: Text(m.code),
                                  subtitle: Text(m.name),
                                  onTap: () =>
                                      openMaster(context, d, m: m, bundle: false)),
                          ],
                        ),
                  ]))
            : list.isEmpty
            ? const EmptyNote('Nothing here yet.')
            : ListView.builder(
                padding: const EdgeInsets.only(top: 4, bottom: 40),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final m = list[i];
                  final links = d.linksOf[m.code]?.length ?? 0;
                  final cost = costOf(m, d.all);
                  final can = d.sellableOf(m);
                  return Pickable(
                      key: ValueKey(m.code),
                      id: m.code,
                      picked: _picked,
                      onChanged: () => setState(() {}),
                      child: RowCard(
                    leading: SkuPhoto(m.photo),
                    title: m.code,
                    subtitle: [
                      if (m.name.isNotEmpty) m.name,
                      if (m.category.isNotEmpty) m.category,
                      links == 0
                          ? 'No channel SKUs'
                          : '$links channel SKU${links == 1 ? '' : 's'}',
                    ].join(' · '),
                    under: m.isBundle
                        ? Text(
                            m.parts.entries
                                .map((e) => '${e.value} × ${e.key}')
                                .join(' + '),
                            style: mutedSmall)
                        : null,
                    onTap: () => openMaster(context, d,
                        m: m, bundle: widget.bundles),
                    right: [
                      Figure('Cost', cost == null ? '–' : rs(cost)),
                      Figure('Available', can == null ? '–' : qtyText(can)),
                      Switch(
                        value: m.active,
                        onChanged: (v) async {
                          try {
                            await saveMaster(m.code, {'active': v});
                          } catch (e) {
                            if (context.mounted) {
                              toast(context, 'Not saved: $e');
                            }
                          }
                        },
                      ),
                    ],
                  ));
                },
              ),
      ),
    ]);
  }
}

/// A printable page of barcodes, from the master SKU or the product ID.
Future<void> productBarcodes(BuildContext context, List<Msku> rows) async {
  final from = await pickFrom(context, 'Make barcodes from',
      const {'Master SKU': '', 'Product ID': 'SKU is used when there is none'});
  if (from == null || !context.mounted) return;
  await giveShelfLabels(
      context,
      [
        for (final m in rows)
          from == 'Product ID' ? m.info['productId'] ?? m.code : m.code
      ],
      name: 'product-barcodes.html',
      title: 'Product barcodes');
}

Future<bool> bulkCategory(
    BuildContext context, ImsData d, List<Msku> rows) async {
  final v = await pickFrom(context, 'Category for ${rows.length} SKUs',
      {for (final c in d.categories.keys) c: ''},
      allowNew: true);
  if (v == null) return false;
  await ensureNames('categories', [v], d.categories.keys);
  await saveMasters({for (final m in rows) m.code: {'category': v}});
  return true;
}

Future<bool> bulkShelf(BuildContext context, ImsData d, List<Msku> rows) async {
  final v = await pickFrom(
      context, 'Shelf for ${rows.length} SKUs', shelfOptions(d),
      allowNew: true);
  if (v == null) return false;
  await ensureNames('shelves', [v], d.shelves);
  await saveMasters({for (final m in rows) m.code: {'shelf': v}});
  return true;
}

Future<bool> bulkLow(BuildContext context, List<Msku> rows) async {
  final out = await showRecordForm(context,
      title: 'Low stock alert for ${rows.length} SKUs',
      fields: const [FieldSpec('low', 'Alert at or below', type: FieldType.number)]);
  final v = out?['low'];
  if (v is! num || v < 0) return false;
  await saveMasters({for (final m in rows) m.code: {'lowStock': v}});
  return true;
}

/// Deletes many master SKUs. Ones used by a kept bundle or an open kit job stay.
Future<bool> bulkDeleteMasters(
    BuildContext context, ImsData d, List<Msku> rows) async {
  final going = {for (final m in rows) m.code};
  final ok = [
    for (final m in rows)
      if (!d.items.any((x) =>
              !going.contains(x.code) && x.parts.containsKey(m.code)) &&
          !d.jobs.any((j) => j.open && j.code == m.code))
        m
  ];
  final kept = rows.length - ok.length;
  if (ok.isEmpty) {
    toast(context, 'These are used in a bundle or kit job. Remove them there first');
    return false;
  }
  if (!await confirm(
      context,
      'Delete ${ok.length} SKUs?\n\nTheir stock counts are deleted too and '
      'their channel SKUs become un-linked. You can restore them from Settings, Recycle bin.'
      '${kept == 0 ? '' : '\n\n$kept used in a bundle or kit job will stay.'}')) {
    return false;
  }
  for (final m in ok) {
    await deleteMaster(m, d);
  }
  return true;
}

Future<void> openMaster(BuildContext context, ImsData d,
        {Msku? m, required bool bundle}) =>
    showDialog<void>(
        context: context, builder: (_) => _MasterDialog(d, m, bundle));

class _MasterDialog extends StatefulWidget {
  const _MasterDialog(this.d, this.m, this.bundle);
  final ImsData d;
  final Msku? m;
  final bool bundle;

  @override
  State<_MasterDialog> createState() => _MasterDialogState();
}

class _MasterDialogState extends State<_MasterDialog> {
  late final Msku? m = widget.m;
  late final _code = TextEditingController(text: m?.code);
  late final _name = TextEditingController(text: m?.name);
  late final _contents = TextEditingController(text: m?.contents);
  late final _cost =
      TextEditingController(text: m?.cost == null ? '' : qtyText(m!.cost!));
  late final _low = TextEditingController(text: qtyText(m?.low ?? 5));
  late String _category = m?.category ?? '';
  late String _shelf = m?.shelf ?? '';
  late bool _kit = m?.kit ?? false;
  late String _photo = m?.photo ?? '';
  late final Map<String, int> _parts = {...?m?.parts};
  late final _info = {
    for (final f in detailFields)
      f.$1: TextEditingController(text: m?.info[f.$1])
  };
  List<String> _errors = const [];

  @override
  void dispose() {
    for (final c in [_code, _name, _contents, _cost, _low, ..._info.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final d = widget.d;
    final code = m?.code ?? _code.text.trim();
    final cost = _cost.text.trim().isEmpty ? null : parseNum(_cost.text);
    final low = parseNum(_low.text);
    final e = <String>[
      if (!validName(code)) 'Enter a SKU (without /)',
      if (m == null && findCode(code, d.all.keys) != null)
        '$code already exists',
      if (_cost.text.trim().isNotEmpty && (cost == null || cost < 0))
        'Cost is not a correct number',
      if (low == null || low < 0) 'Low stock alert is not a correct number',
      if (widget.bundle && _parts.isEmpty) 'Add at least one part',
      for (final f in detailFields)
        if (numberDetails.contains(f.$1) &&
            _info[f.$1]!.text.trim().isNotEmpty &&
            (parseNum(_info[f.$1]!.text) ?? -1) < 0)
          '${f.$2} is not a correct number',
      if (m != null && m!.kit && !_kit && m!.good + m!.bad > 0)
        'Packed kits are still in stock. Bring them to 0 first',
    ];
    if (e.isNotEmpty) {
      setState(() => _errors = e);
      return;
    }
    await ensureNames('categories', [_category], d.categories.keys);
    await ensureNames('shelves', [_shelf], d.shelves);
    await saveMaster(code, {
      'name': _name.text.trim(),
      'photo': _photo,
      'contents': _contents.text.trim(),
      'category': _category,
      'shelf': _shelf,
      'cost': cost,
      'lowStock': low,
      'kit': widget.bundle && _kit,
      'parts': _parts,
      'info': {
        for (final e in _info.entries) e.key: e.value.text.trim(),
      },
    });
    if (!mounted) return;
    toast(context, '$code saved');
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final d = widget.d;
    final used = d.items.where((x) => x.parts.containsKey(m!.code)).toList();
    if (used.isNotEmpty) {
      setState(() => _errors = [
            'Used in ${used.map((x) => x.code).join(', ')}. Remove it there first'
          ]);
      return;
    }
    if (d.jobs.any((j) => j.open && j.code == m!.code)) {
      setState(() => _errors = ['It has an open kit job. Close that first']);
      return;
    }
    final links = d.linksOf[m!.code]?.length ?? 0;
    final ok = await confirm(
        context,
        'Delete ${m!.code}?\n\nIts stock count is deleted too'
        '${links == 0 ? '' : ' and $links channel SKUs become un-linked'}. '
        'You can restore them from Settings, Recycle bin.');
    if (!ok) return;
    await deleteMaster(m!, d);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    const gap = SizedBox(height: 14);
    return AlertDialog(
      title: Text(m?.code ?? (widget.bundle ? 'New bundle' : 'New product')),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 6),
                Row(children: [
                  SkuPhoto(_photo, size: 64),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final v = await pickPhoto();
                          if (v != null && mounted) setState(() => _photo = v);
                        } catch (e) {
                          if (context.mounted) {
                            toast(context, 'Photo not added: $e');
                          }
                        }
                      },
                      icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                      label: Text(_photo.isEmpty ? 'Add photo' : 'Change photo')),
                  if (_photo.isNotEmpty)
                    TextButton(
                        onPressed: () => setState(() => _photo = ''),
                        child: const Text('Remove')),
                ]),
                gap,
                if (m == null) ...[
                  TextField(
                      controller: _code,
                      decoration: InputDecoration(
                          labelText: widget.bundle
                              ? 'Bundle SKU *'
                              : 'Master SKU *')),
                  gap,
                ],
                TextField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'Name')),
                gap,
                if (widget.bundle) ...[
                  const Text('Parts in 1 bundle',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  for (final p in _parts.keys.toList())
                    Row(children: [
                      Expanded(child: Text(p)),
                      IconButton(
                          tooltip: 'Less',
                          onPressed: () => setState(() {
                                final v = _parts[p]! - 1;
                                v < 1 ? _parts.remove(p) : _parts[p] = v;
                              }),
                          icon: const Icon(Icons.remove_circle_outline)),
                      Text('${_parts[p]}',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      IconButton(
                          tooltip: 'More',
                          onPressed: () =>
                              setState(() => _parts[p] = _parts[p]! + 1),
                          icon: const Icon(Icons.add_circle_outline)),
                    ]),
                  const SizedBox(height: 10),
                  PickField(
                    label: 'Add a part',
                    value: '',
                    options: skuOptions(d,
                        where: (x) => !x.isBundle && x.code != m?.code),
                    onPicked: (v) =>
                        setState(() => _parts[v] = (_parts[v] ?? 0) + 1),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _kit,
                    onChanged: (v) => setState(() => _kit = v ?? false),
                    title: const Text('Packed in advance (kit with own stock)'),
                  ),
                  gap,
                ] else ...[
                  TextField(
                      controller: _contents,
                      decoration: const InputDecoration(
                          labelText: 'What is in 1 piece')),
                  gap,
                ],
                PickField(
                    label: 'Category',
                    value: _category,
                    options: d.categories
                        .map((k, v) => MapEntry(k, v.isEmpty ? '' : 'GST $v%')),
                    allowNew: true,
                    onPicked: (v) => setState(() => _category = v)),
                gap,
                Row(children: [
                  Expanded(
                    child: TextField(
                        controller: _cost,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                            labelText: 'Cost (₹)',
                            helperText: widget.bundle
                                ? 'Empty = parts total'
                                : null)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                        controller: _low,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                            labelText: 'Low stock alert')),
                  ),
                ]),
                if (!widget.bundle || _kit) ...[
                  gap,
                  PickField(
                      label: 'Shelf',
                      value: _shelf,
                      options: shelfOptions(d),
                      allowNew: true,
                      onPicked: (v) => setState(() => _shelf = v)),
                ],
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(top: 6),
                  title: const Text('Size, weight, HSN and more'),
                  children: [
                    Wrap(spacing: 12, runSpacing: 14, children: [
                      for (final f in detailFields)
                        SizedBox(
                          width: 150,
                          child: TextField(
                              controller: _info[f.$1],
                              keyboardType: numberDetails.contains(f.$1)
                                  ? const TextInputType.numberWithOptions(
                                      decimal: true)
                                  : TextInputType.text,
                              decoration: InputDecoration(labelText: f.$2)),
                        ),
                    ]),
                  ],
                ),
                ErrorBox(_errors),
              ]),
        ),
      ),
      actions: [
        if (m != null)
          BusyButton(
              label: 'Delete',
              icon: Icons.delete_outline,
              outlined: true,
              onPressed: _delete),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        BusyButton(label: 'Save', onPressed: _save),
      ],
    );
  }
}
