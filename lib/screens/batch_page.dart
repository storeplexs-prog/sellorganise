import 'package:flutter/material.dart';

import '../ims/order_logic.dart' show fromApi;
import '../bulk.dart';
import '../data.dart';
import '../ims/files.dart';
import '../label_docs.dart';
import '../rtd.dart';
import '../widgets.dart';
import 'dispatch_page.dart' show quickDispatch;
import 'order_table.dart';
import 'pick_settings.dart';
import 'return_otc.dart';
import 'so_table.dart';
import '../listing_photo.dart';
import 'ops_board.dart' show isUpcoming;
import 'camera_scan.dart';

/// Orders grouped into picklists, or into manifests (one per day and account).
Map<String, List<T>> groupBatches<T>(Iterable<T> docs,
    Map<String, dynamic> Function(T) data, bool manifests) {
  final out = <String, List<T>>{};
  for (final d in docs) {
    final o = data(d);
    final id = s(o[manifests ? 'manifest' : 'picklist']);
    if (id.isEmpty) continue;
    out
        .putIfAbsent(manifests ? '$id · ${s(o['account'])}' : id, () => [])
        .add(d);
  }
  return out;
}

/// Still needs work: not picked yet, or not handed over yet.
bool batchOpen(Iterable<Map<String, dynamic>> orders, bool manifests) =>
    orders.any((o) => manifests
        ? s(o['status']) == 'Ready to ship'
        : s(o['status']) == 'Pending' &&
            o['picked'] != true &&
            !isUpcoming(o, DateTime.now()));

/// One row of the Picklists or Manifests table.
class _Batch {
  _Batch(this.key, this.id, this.account, this.docs, this.extra);
  final String key, id, account;
  final List<Doc> docs;

  /// What "Add Manifest" saved for it.
  final Map<String, dynamic> extra;

  List<Map<String, dynamic>> get orders => [for (final d in docs) d.data()];

  String get courier {
    final all = {
      for (final o in orders)
        if (s(o['courier']).isNotEmpty) s(o['courier'])
    };
    if (all.isEmpty) return s(extra['courier']);
    return all.join(', ');
  }

  bool open(bool manifests) =>
      (manifests && docs.isEmpty) || batchOpen(orders, manifests);

  num get created {
    final saved = n(extra['at']);
    if (saved > 0) return saved;
    final t = timeOf(orders, id.startsWith('PL-') ? 'tPicklist' : 'tManifest');
    if (t > 0) return t;
    final secs = int.tryParse(id.replaceFirst(RegExp(r'^(PL|ML)-'), ''));
    return secs == null ? 0 : secs * 1000;
  }
}

class BatchPage extends StatefulWidget {
  const BatchPage({super.key, required this.manifests});
  final bool manifests;

  @override
  State<BatchPage> createState() => _BatchPageState();
}

class _BatchPageState extends State<BatchPage> {
  bool _open = true;
  final _picked = <String>{};
  final _filters = <String, String>{};

  bool get manifests => widget.manifests;

  /// Manifests made with "Add Manifest", which may still be empty.
  final _manifestDoc = col('settings').doc('manifests');

  Future<List<Map<String, dynamic>>> _saved() async => [
        for (final m in ((await _manifestDoc.get()).data()?['list'] as List?) ??
            const [])
          Map<String, dynamic>.from(m as Map)
      ];

  Future<void> _add(List<Doc> docs, List<String> accounts) async {
    if (accounts.isEmpty) return toast(context, 'Add a channel first');
    var account = accounts.first;
    final couriers = {
      for (final d in docs)
        if (s(d.data()['courier']).isNotEmpty) s(d.data()['courier']),
      'Ekart Logistics',
      'Delhivery',
      'Xpressbees',
      'Shadowfax',
      'Ecom Express',
      'ATS',
    }.toList();
    var courier = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: const Text('Add a manifest'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: account,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Channel'),
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(value: a, child: Text(a))
                ],
                onChanged: (v) => set(() => account = v ?? account),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: courier,
                isExpanded: true,
                decoration:
                    const InputDecoration(labelText: 'Shipping partner'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Any')),
                  for (final c in couriers)
                    DropdownMenuItem(value: c, child: Text(c))
                ],
                onChanged: (v) => set(() => courier = v ?? ''),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Create')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      final list = await _saved();
      await _manifestDoc.set({
        'list': [
          {
            'id': 'ML-${now ~/ 1000}',
            'account': account,
            'courier': courier,
            'at': now
          },
          ...list.take(199),
        ]
      });
    } catch (e) {
      if (mounted) toast(context, 'Manifest not made: $e');
    }
  }

  /// Scan packed parcels into a manifest.
  Future<void> _addShipments(_Batch b, List<Doc> all) async {
    final code = TextEditingController();
    final focus = FocusNode();
    final log = <String>[];
    final done = <String>{};
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) {
          Future<void> scan(String raw) async {
            final v = raw.trim().toLowerCase();
            code.clear();
            focus.requestFocus();
            if (v.isEmpty) return;
            final hit = [
              for (final d in all)
                if (!done.contains(d.id) &&
                    s(d.data()['status']) == 'Ready to ship' &&
                    s(d.data()['manifest']).isEmpty &&
                    s(d.data()['account']) == b.account &&
                    (s(d.data()['orderId']).toLowerCase() == v ||
                        s(d.data()['tracking']).toLowerCase() == v))
                  d
            ];
            if (hit.isEmpty) {
              set(() => log.insert(
                  0, '$raw: no packed order of this channel without manifest'));
              return;
            }
            done.addAll([for (final d in hit) d.id]);
            var line = '$raw: added';
            try {
              final rtd = await readyOnPanel([for (final d in hit) d.data()]);
              final ok = [
                for (final d in hit)
                  if (rtd.ready.contains(s(d.data()['orderId']))) d.reference
              ];
              await writeMany(ok, {'manifest': b.id});
              if (ok.length < hit.length) {
                done.removeAll([for (final d in hit) d.id]);
                line = '$raw: not added. ${rtd.why.values.join(', ')}';
              }
            } catch (e) {
              done.removeAll([for (final d in hit) d.id]);
              line = '$raw: not added. $e';
            }
            if (context.mounted) set(() => log.insert(0, line));
          }

          return AlertDialog(
            title: Text('Add shipments to ${b.id}'),
            content: SizedBox(
              width: 460,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: code,
                    focusNode: focus,
                    autofocus: true,
                    onSubmitted: scan,
                    decoration: InputDecoration(
                        suffixIcon: cameraButton(context, scan,
                            status: () => log.isEmpty ? '' : log.first),
                        prefixIcon: const Icon(Icons.qr_code_scanner),
                        hintText: 'Scan tracking ID or order ID')),
                const SizedBox(height: 8),
                SizedBox(
                  height: 220,
                  child: ListView(children: [
                    for (final line in log)
                      Text(line, style: const TextStyle(fontSize: 12.5))
                  ]),
                ),
              ]),
            ),
            actions: [
              FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'))
            ],
          );
        },
      ),
    );
  }

  void _sheet(_Batch b) {
    manifests
        ? giveSheet(context, 'manifest-${b.id}.xlsx', [
            ['#', 'Order ID', 'SKU', 'Qty', 'Tracking ID', 'Courier signature'],
            for (final (i, o) in b.orders.indexed)
              [i + 1, o['orderId'], o['sku'], o['qty'], o['tracking'], ''],
          ])
        : givePickList(context, b.orders);
  }

  Future<void> _close(_Batch b) async {
    if (!await confirm(
        context,
        manifests
            ? 'Mark all orders in this manifest dispatched?'
            : 'Mark all orders in this picklist picked?')) {
      return;
    }
    await writeMany([
      for (final d in b.docs)
        if (s(d.data()['status']) == (manifests ? 'Ready to ship' : 'Pending') &&
            !(manifests && fromApi(d.data())) &&
            !(!manifests && isUpcoming(d.data(), DateTime.now())))
          d.reference
    ], manifests ? {'status': 'Shipped'} : {'picked': true});
  }

  Future<void> _remove(_Batch b) async {
    if (!await confirm(context,
        'Delete manifest ${b.id}? Its orders stay, without a manifest.')) {
      return;
    }
    await writeMany([for (final d in b.docs) d.reference], {'manifest': ''});
    final list = await _saved();
    await _manifestDoc.set({
      'list': [
        for (final m in list)
          if (!(s(m['id']) == b.id && s(m['account']) == b.account)) m
      ]
    });
  }

  void _show(_Batch b) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(b.id),
        content: SizedBox(
          width: 520,
          height: 360,
          child: ListView(children: [
            for (final o in b.orders)
              ListTile(
                dense: true,
                leading: ListingPhoto(s(o['account']), s(o['sku']), size: 36),
                title: Text(s(o['orderId'])),
                subtitle: Text(
                    '${s(o['sku'])} · Qty ${n(o['qty']).toStringAsFixed(0)} · ${s(o['status'])}'),
              ),
          ]),
        ),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'))
        ],
      ),
    );
  }

  Widget _actions(_Batch b, List<Doc> all) {
    final items = <String, VoidCallback>{
      manifests ? 'Download manifest' : 'Download pick list': () => _sheet(b),
      'View orders': () => _show(b),
      'Download labels': () =>
          downloadOrderDocs(context, b.orders, DocKind.label),
      if (_open) manifests ? 'Mark dispatched' : 'Mark picked': () => _close(b),
      if (manifests && _open) 'Delete manifest': () => _remove(b),
    };
    return Row(children: [
      if (manifests && _open)
        FilledButton.icon(
            onPressed: () => _addShipments(b, all),
            icon: const Icon(Icons.qr_code_scanner, size: 16),
            label: const Text('Add shipments'))
      else
        FilledButton.icon(
            onPressed: () => _sheet(b),
            icon: const Icon(Icons.download, size: 16),
            label: const Text('Download')),
      PopupMenuButton<String>(
        tooltip: 'More',
        onSelected: (v) => items[v]!(),
        itemBuilder: (_) => [
          for (final k in items.keys) PopupMenuItem(value: k, child: Text(k))
        ],
      ),
    ]);
  }

  List<SoColumn<_Batch>> _columns(List<Doc> all) {
    SoColumn<_Batch> col(
            String title, double width, String Function(_Batch) value,
            {String? filter, bool bold = false}) =>
        SoColumn(title, width, (b) => cellText(value(b), bold: bold),
            sort: value, text: value, filter: filter);
    String count(_Batch b) => '${orderCount(b.orders)}';
    return [
      col(manifests ? 'Manifest ID' : 'Picklist', 160, (b) => b.id,
          bold: true),
      if (manifests) col('Channel', 190, (b) => b.account, filter: 'Channel'),
      if (manifests)
        col('Shipping partner', 150, (b) => b.courier,
            filter: 'Shipping partner'),
      col('Created on', 140, (b) => whenText(b.created)),
      if (!_open)
        col(
            manifests ? 'Completed on' : 'Closed on',
            140,
            (b) => whenText(timeOf(
                b.orders, manifests ? 'tDispatched' : 'tPicked',
                last: true))),
      if (manifests) col('Shipments scanned', 130, count),
      if (!manifests) col('Total shipments', 120, count),
      if (!manifests && _open)
        col(
            'Quantity to pick',
            130,
            (b) => oncePerLine(b.orders)
                .fold<num>(0, (a, o) => a + (n(o['qty']) <= 0 ? 1 : n(o['qty'])))
                .toStringAsFixed(0)),
      if (!manifests && !_open)
        col(
            'Cancelled shipments',
            140,
            (b) =>
                '${orderCount(b.orders.where((o) => s(o['status']) == 'Cancelled'))}'),
      if (!manifests && !_open)
        col(
            'Labels status',
            130,
            (b) =>
                '${orderCount(b.orders.where((o) => o['labelAt'] != null))} of ${count(b)}'),
      if (manifests && !_open)
        col(
            'Failed shipments',
            120,
            (b) =>
                '${orderCount(b.orders.where((o) => s(o['status']) == 'Cancelled'))}'),
      SoColumn('Actions', 200, (b) => _actions(b, all)),
    ];
  }

  @override
  Widget build(BuildContext context) => AccountsBuilder(
        builder: (context, accounts) => QueryList(
          query: col('orders').orderBy('date', descending: true).limit(2000),
          builder: (context, docs) => StreamBuilder(
            stream: _manifestDoc.snapshots(),
            builder: (context, snap) {
              final groups =
                  groupBatches<Doc>(docs, (d) => d.data(), manifests);
              final extra = <String, Map<String, dynamic>>{
                if (manifests)
                  for (final m
                      in (snap.data?.data()?['list'] as List?) ?? const [])
                    '${s((m as Map)['id'])} · ${s(m['account'])}':
                        Map<String, dynamic>.from(m)
              };
              final rows = [
                for (final key in {...groups.keys, ...extra.keys})
                  _Batch(
                      key,
                      key.split(' · ').first,
                      manifests ? key.split(' · ').skip(1).join(' · ') : '',
                      groups[key] ?? const [],
                      extra[key] ?? const {})
              ]..sort((a, b) => b.created.compareTo(a.created));
              final options = {
                'Channel': {for (final r in rows) r.account}.toList(),
                'Shipping partner': {for (final r in rows) r.courier}.toList(),
              };
              final shown = [
                for (final r in rows)
                  if (r.open(manifests) == _open &&
                      (_filters['Channel'] == null ||
                          r.account == _filters['Channel']) &&
                      (_filters['Shipping partner'] == null ||
                          r.courier == _filters['Shipping partner']))
                    r
              ];
              final name = manifests ? 'Manifests' : 'Picklists';
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PageHead(name,
                        onSettings: manifests
                            ? null
                            : () => editPickSettings(context),
                        actions: [
                          if (manifests)
                            OutlinedButton(
                                onPressed: () => showPickupOtc(context),
                                child: const Text('Pickup OTP')),
                          if (manifests)
                            OutlinedButton(
                                onPressed: () => quickDispatch(context, [
                                      for (final d in docs)
                                        if (s(d.data()['status']) ==
                                            'Ready to ship')
                                          d
                                    ]),
                                child: const Text('Quick dispatch')),
                          if (manifests)
                            FilledButton.icon(
                                onPressed: () => _add(docs, accounts),
                                icon: const Icon(Icons.add, size: 18),
                                label: const Text('Add manifest')),
                        ]),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Wrap(spacing: 8, children: [
                        for (final (open, label) in [
                          (true, 'Open $name'),
                          (false, 'Closed $name')
                        ])
                          ChoiceChip(
                              label: Text(label),
                              selected: _open == open,
                              onSelected: (_) => setState(() {
                                    _open = open;
                                    _picked.clear();
                                  })),
                      ]),
                    ),
                    Expanded(
                      child: SoTable<_Batch>(
                        key: ValueKey(_open),
                        rows: shown,
                        columns: _columns(docs),
                        keyOf: (r) => r.key,
                        picked: _picked,
                        onChanged: () => setState(() {}),
                        filterOptions: options,
                        filters: _filters,
                        csvName: name.toLowerCase(),
                        onTap: _show,
                      ),
                    ),
                  ]);
            },
          ),
        ),
      );
}
