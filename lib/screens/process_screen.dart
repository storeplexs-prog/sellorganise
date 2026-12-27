import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../bulk.dart';
import '../data.dart';
import '../ims/files.dart';
import '../ims/logic.dart';
import '../label_docs.dart';
import '../otp.dart' show mailService;
import '../photo.dart';
import '../ui.dart';
import '../widgets.dart';
import 'dispatch_page.dart';
import 'ims/products_page.dart' show productBarcodes;
import 'invi_extras.dart';
import 'ops_board.dart';
import 'order_detail_page.dart';
import 'pick_settings.dart';
import 'putaway_page.dart';
import 'return_otc.dart';
import 'so_table.dart';

/// SKU -> total pieces to pick, biggest first.
List<(String, num, int)> pickList(Iterable<Map<String, dynamic>> orders) {
  final qty = <String, num>{}, of = <String, List<Map<String, dynamic>>>{};
  for (final o in oncePerLine(orders)) {
    final sku = s(o['sku']).isEmpty ? 'No SKU' : s(o['sku']);
    qty[sku] = (qty[sku] ?? 0) + (n(o['qty']) <= 0 ? 1 : n(o['qty']));
    (of[sku] ??= []).add(o);
  }
  return [for (final k in qty.keys) (k, qty[k]!, orderCount(of[k]!))]
    ..sort((a, b) => b.$2.compareTo(a.$2));
}

/// Extra shipment filters. 'All' means the filter is off.
const qtyFilters = ['All quantities', 'Single qty', 'Multi qty'];
const dateFilters = ['Any date', 'Today', 'Yesterday', 'Last 7 days'];

/// The stages, with the extra lists beside them.
const shipmentTabs = [
  ...stages, 'Pending putaway', 'Upcoming', 'Failed'
];

/// Whether an order passes the date filter. [date] is yyyy-mm-dd.
bool dateMatches(String filter, String date, DateTime now) {
  final day = date.length >= 10 ? date.substring(0, 10) : date;
  return switch (filter) {
    'Today' => day == ymd(now),
    'Yesterday' => day == ymd(now.subtract(const Duration(days: 1))),
    'Last 7 days' =>
      day.compareTo(ymd(now.subtract(const Duration(days: 6)))) >= 0,
    _ => true,
  };
}

/// Order IDs with more than one piece, over all their lines.
Set<String> multiOrders(Iterable<Map<String, dynamic>> orders) {
  final qty = <String, num>{};
  for (final o in oncePerLine(orders)) {
    qty[s(o['orderId'])] =
        (qty[s(o['orderId'])] ?? 0) + (n(o['qty']) <= 0 ? 1 : n(o['qty']));
  }
  return {
    for (final e in qty.entries)
      if (e.value > 1) e.key
  };
}

/// Orders waiting to be packed or handed over, oldest first.
class ProcessScreen extends StatefulWidget {
  const ProcessScreen({super.key, this.initial = 0, this.embedded = false});

  /// Shown inside the main window, which already has a title.
  final bool embedded;

  /// Stage to open first.
  final int initial;

  @override
  State<ProcessScreen> createState() => _ProcessScreenState();
}

class _ProcessScreenState extends State<ProcessScreen> {
  final _filters = <String, String>{};
  final _picked = <String>{};
  Map<String, Msku> _masters = const {};
  Map<String, String> _links = const {};
  int _sync = 0;
  StreamSubscription<Object?>? _syncSub;

  @override
  void initState() {
    super.initState();
    _load();
    _syncSub = col('syncStatus').snapshots().listen((q) {
      var last = 0;
      for (final d in q.docs) {
        final at = d.data()['okAt'];
        if (at is Timestamp && at.millisecondsSinceEpoch > last) {
          last = at.millisecondsSinceEpoch;
        }
      }
      if (mounted) setState(() => _sync = last);
    }, onError: (Object e) => debugPrint('Sync status: $e'));
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final m = await col('masterSkus').get();
      final l = await col('listingMap').get();
      if (!mounted) return;
      setState(() {
        _masters = {for (final d in m.docs) d.id: Msku.fromMap(d.id, d.data())};
        _links = {
          for (final d in l.docs)
            if (s(d.data()['master']).isNotEmpty)
              '${s(d.data()['account'])}|${s(d.data()['sku'])}'.toLowerCase():
                s(d.data()['master'])
        };
      });
    } catch (e) {
      if (mounted) toast(context, 'Stock not loaded: $e');
    }
  }

  Msku? _masterOf(Map<String, dynamic> o) {
    final sku = s(o['sku']).trim();
    final linked = _links['${s(o['account'])}|$sku'.toLowerCase()];
    final code =
        (linked ?? '').isNotEmpty ? linked : findCode(sku, _masters.keys);
    return _masters[code];
  }

  /// Why an order cannot be processed, empty when it can.
  String _problem(Map<String, dynamic> o) {
    final m = _masterOf(o);
    if (m == null) return 'Unknown or unlinked SKU';
    final have = sellable(m, _masters, const {});
    if (have == null) return 'Inventory not counted';
    return have < n(o['qty']) ? 'Inventory not available ($have)' : '';
  }

  bool _inTab(Map<String, dynamic> o, String stage, DateTime now) =>
      switch (stage) {
        'Pending putaway' => putawayTab(o) == 'Pending',
        'Upcoming' => isUpcoming(o, now),
        'Failed' => stageOf(o) == 'New' &&
            !isUpcoming(o, now) &&
            _problem(o).isNotEmpty,
        'New' => stageOf(o) == 'New' && !isUpcoming(o, now),
        _ => stageOf(o) == stage,
      };

  /// What "More filters" and the column funnels can choose by.
  Map<String, String Function(Map<String, dynamic>)> _values(
          Set<String> multi, DateTime now) =>
      {
        'Channel name': (o) => s(o['account']),
        'SKU': (o) => s(o['sku']),
        'Master SKU': (o) => _masterOf(o)?.code ?? '',
        'Product category': (o) => _masterOf(o)?.category ?? '',
        'Quantity': (o) =>
            multi.contains(s(o['orderId'])) ? 'Multi qty' : 'Single qty',
        'Fulfil by': (o) => s(o['shipBy']),
        'Replacement order': (o) => s(o['replacement']) == 'Yes' ? 'Yes' : 'No',
        'Order date': (o) => s(o['date']).length >= 10
            ? s(o['date']).substring(0, 10)
            : s(o['date']),
        'Payment mode': (o) => s(o['payment']),
        'SLA criteria': (o) => switch (slaState(o, now)) {
              'late' => 'Breached',
              'due' => 'Due today',
              _ => 'Due later',
            },
        'State name': (o) => s(o['state']),
        'Buyer pincode': (o) => s(o['pincode']),
        'Courier partner': (o) => s(o['courier']),
        'Picklist': (o) => s(o['picklist']),
        'Manifest': (o) => s(o['manifest']),
        'Labels': (o) => o['labelAt'] == null ? 'Undownloaded' : 'Downloaded',
        'Reason': _problem,
      };

  Future<void> _moreFilters(Map<String, List<String>> options) async {
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: const Text('More filters'),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Wrap(spacing: 12, runSpacing: 12, children: [
                for (final e in options.entries)
                  if (e.key != 'SKU' && e.key != 'Reason')
                    SizedBox(
                      width: 200,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('${e.key}${_filters[e.key]}'),
                        value: _filters[e.key] ?? '',
                        isExpanded: true,
                        decoration: InputDecoration(labelText: e.key),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('All')),
                          for (final v in {
                            ...e.value,
                            if (_filters[e.key] != null) _filters[e.key]!
                          })
                            DropdownMenuItem(
                                value: v,
                                child:
                                    Text(v, overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (v) => set(() => v == null || v.isEmpty
                            ? _filters.remove(e.key)
                            : _filters[e.key] = v),
                      ),
                    ),
              ]),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => set(_filters.clear),
                child: const Text('Clear all')),
            FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Apply filters')),
          ],
        ),
      ),
    );
    if (mounted) setState(_picked.clear);
  }

  Future<void> _say(String text) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
            content: SingleChildScrollView(child: SelectableText(text)),
            actions: [
              FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('OK'))
            ],
          ));

  Future<void> _picklist(List<Doc> r) async {
    final id = 'PL-${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    await writeMany(r.map((d) => d.reference), {'picklist': id});
    if (mounted) toast(context, 'Picklist $id made');
  }

  /// Packs Flipkart orders through the API, which makes label and invoice.
  Future<bool> _generate(List<Doc> r) async {
    final list = await mailService({'action': 'api_list'});
    if (!mounted) return false;
    if (list['ok'] != true) {
      await _say('${list['error']}');
      return false;
    }
    final accounts = {
      for (final a in list['list'] as List)
        if ((a as Map)['portal'] == 'Flipkart') '${a['account']}'
    };
    final mine = [
      for (final d in r)
        if (accounts.contains(s(d.data()['account']))) d
    ];
    final other = r.length - mine.length;
    if (mine.isEmpty) {
      await _say('Labels can be generated from here for Flipkart orders only. '
          'For the others, download them on the portal and sort them in Label sorting.');
      return false;
    }
    if (!await confirm(
        context,
        'Pack ${mine.length} Flipkart order lines and make their label and invoice?'
        '${other > 0 ? ' $other other lines are left as they are.' : ''}')) {
      return false;
    }
    final said = <String>[];
    final batch = 'B-${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    for (final a in accounts) {
      final part = [
        for (final d in mine)
          if (s(d.data()['account']) == a) d
      ];
      final ids = {for (final d in part) s(d.data()['orderId'])}.toList();
      for (var i = 0; i < ids.length; i += 50) {
        final res = await mailService({
          'action': 'api_fk_pack',
          'account': a,
          'orderIds': ids.skip(i).take(50).toList(),
        });
        if (res['ok'] != true) {
          said.add('$a: ${res['error']}');
          continue;
        }
        final done = {
          for (final x in (res['orderIds'] as List?) ?? const []) '$x'
        };
        await writeMany([
          for (final d in part)
            if (done.contains(s(d.data()['orderId']))) d.reference
        ], {
          'status': 'Ready to ship',
          'batch': batch,
          'batchAt': DateTime.now().millisecondsSinceEpoch,
        });
        said.add('$a: ${done.length} packed');
        for (final f in (res['failed'] as List?) ?? const []) {
          said.add('$f');
        }
      }
    }
    if (mounted) await _say(said.join('\n'));
    return true;
  }

  /// Tells Flipkart these packed orders are ready for pickup.
  Future<bool> _ready(List<Doc> r) async {
    final list = await mailService({'action': 'api_list'});
    if (!mounted) return false;
    if (list['ok'] != true) {
      await _say('${list['error']}');
      return false;
    }
    final byAccount = <String, List<String>>{};
    for (final a in list['list'] as List) {
      if ((a as Map)['portal'] != 'Flipkart') continue;
      final ids = {
        for (final d in r)
          if (s(d.data()['account']) == '${a['account']}')
            s(d.data()['orderId'])
      };
      if (ids.isNotEmpty) byAccount['${a['account']}'] = ids.toList();
    }
    if (byAccount.isEmpty) {
      await _say('This works for Flipkart orders only.');
      return false;
    }
    final count = byAccount.values.fold(0, (sum, ids) => sum + ids.length);
    if (!await confirm(
        context, 'Mark $count orders ready to dispatch on Flipkart?')) {
      return false;
    }
    final said = <String>[];
    for (final e in byAccount.entries) {
      for (var i = 0; i < e.value.length; i += 50) {
        final res = await mailService({
          'action': 'api_fk_dispatch',
          'account': e.key,
          'orderIds': e.value.skip(i).take(50).toList(),
        });
        if (res['ok'] != true) {
          said.add('${e.key}: ${res['error']}');
          continue;
        }
        said.add(
            '${e.key}: ${(res['done'] as List).length} shipments marked ready');
        for (final f in (res['failed'] as List?) ?? const []) {
          said.add('$f');
        }
      }
    }
    if (mounted) await _say(said.join('\n'));
    return true;
  }

  Future<void> _docs(List<Doc> r, DocKind kind, {bool fresh = false}) async {
    final got = await downloadOrderDocs(
        context, [for (final d in r) d.data()], kind,
        fresh: fresh);
    if (kind == DocKind.invoice) return;
    await writeMany([
      for (final d in r)
        if (got.contains(s(d.data()['orderId']))) d.reference
    ], {'labelAt': DateTime.now().millisecondsSinceEpoch});
  }

  Future<void> _link(Map<String, dynamic> o) async {
    var code = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Link ${s(o['sku'])}'),
        content: SizedBox(
          width: 420,
          child: DropdownMenu<String>(
            width: 420,
            enableFilter: true,
            requestFocusOnTap: true,
            label: const Text('Master SKU'),
            onSelected: (v) => code = v ?? '',
            dropdownMenuEntries: [
              for (final c in _masters.keys.toList()..sort())
                DropdownMenuEntry(value: c, label: c)
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Link')),
        ],
      ),
    );
    if (ok != true || code.isEmpty) return;
    try {
      final account = s(o['account']), sku = s(o['sku']);
      await col('listingMap')
          .doc(Uri.encodeComponent('$account|$sku'))
          .set({'sku': sku, 'account': account, 'master': code},
              SetOptions(merge: true));
      await _load();
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    }
  }

  List<BulkAction<Doc>> _actions(String stage) {
    BulkAction<Doc> act(String name, IconData icon,
            Future<void> Function(List<Doc>) run) =>
        BulkAction(name, icon, (r) async {
          await run(r);
          return true;
        });
    final docs = [
      act('Download labels', Icons.receipt_long,
          (r) => _docs(r, DocKind.label)),
      act('Download invoice', Icons.description_outlined,
          (r) => _docs(r, DocKind.invoice)),
      act('Download combined', Icons.library_books_outlined,
          (r) => _docs(r, DocKind.both)),
    ];
    final sheet = act('Manifest sheet', Icons.assignment_outlined, (r) async {
      await giveSheet(context, 'manifest-${today()}.xlsx', [
        ['#', 'Order ID', 'Account', 'SKU', 'Qty', 'Courier signature'],
        for (final (i, d) in r.indexed)
          [
            i + 1,
            d.data()['orderId'],
            d.data()['account'],
            d.data()['sku'],
            d.data()['qty'],
            '',
          ],
      ]);
    });
    final pick = act('Download pick list', Icons.download,
        (r) => givePickList(context, r.map((d) => d.data()).toList()));
    move(String name, Map<String, dynamic> v) => act(name, Icons.check,
        (r) => writeMany(r.map((d) => d.reference), v));
    final generate =
        BulkAction<Doc>('Generate label & invoice', Icons.print, _generate);
    return switch (stage) {
      'New' => [
          act('Generate picklist', Icons.playlist_add, _picklist),
          generate,
          move('Mark picked', {'picked': true}),
          pick,
        ],
      'Picked' => [
          generate,
          move('Mark packed', {'status': 'Ready to ship'}),
          pick,
        ],
      'Ready to ship' => [
          ...docs,
          act('Regenerate labels', Icons.refresh,
              (r) => _docs(r, DocKind.label, fresh: true)),
          act('Download product tag', Icons.qr_code_2, (r) async {
            final items = {
              for (final d in r)
                if (_masterOf(d.data()) != null)
                  _masterOf(d.data())!.code: _masterOf(d.data())!
            };
            await productBarcodes(context, items.values.toList());
          }),
          BulkAction<Doc>(
              'Ready to dispatch on Flipkart', Icons.local_shipping, _ready),
          move('Add to manifest', {'manifest': today()}),
          sheet,
          pick,
        ],
      'Manifest' => [
          ...docs,
          move('Mark dispatched', {'status': 'Shipped'}),
          sheet,
        ],
      'Dispatched' => docs,
      _ => [pick],
    };
  }

  List<SoColumn<Doc>> _columns(String stage, Set<String> multi) {
    const soft = TextStyle(fontSize: 11.5, color: AppColors.muted);
    Widget text(String v) => Text(v.isEmpty ? '—' : v,
        style: const TextStyle(fontSize: 12.5));
    SoColumn<Doc> plain(String title, double width, String Function(Doc) get,
            {String? filter, bool sort = false}) =>
        SoColumn(title, width, (d) => text(get(d)),
            text: get, filter: filter, sort: sort ? get : null);
    String type(Doc d) => multi.contains(s(d.data()['orderId']))
        ? 'Multi Qty'
        : 'Single Qty';
    return [
      SoColumn(
          'Order ID',
          190,
          (d) => Text(s(d.data()['orderId']),
              style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700)),
          sort: (d) => s(d.data()['orderId']),
          text: (d) => s(d.data()['orderId'])),
      plain('Channel Name', 130, (d) => s(d.data()['account']),
          filter: 'Channel name'),
      SoColumn('SKUs', 310, (d) {
        final m = _masterOf(d.data());
        return Row(children: [
          SkuPhoto(m?.photo ?? '', size: 44),
          const SizedBox(width: 8),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  'SKU Name: ${m != null && m.name.isNotEmpty ? m.name : s(d.data()['title'])}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5)),
              Text('Channel SKU: ${s(d.data()['sku'])}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5)),
              Text('Qty: ${n(d.data()['qty']).toStringAsFixed(0)}',
                  style: const TextStyle(
                      fontSize: 11.5, color: AppColors.red)),
            ]),
          ),
        ]);
      }, filter: 'SKU', text: (d) => s(d.data()['sku'])),
      plain('Category', 110, (d) => _masterOf(d.data())?.category ?? '',
          filter: 'Product category'),
      plain('Status', 110, (d) => s(d.data()['status']), sort: true),
      SoColumn(
          'Amount',
          90,
          (d) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                text(n(d.data()['amount']) > 0 ? rs(n(d.data()['amount'])) : ''),
                if (s(d.data()['payment']).isNotEmpty)
                  Text(s(d.data()['payment']), style: soft),
              ]),
          sort: (d) => n(d.data()['amount']),
          text: (d) => n(d.data()['amount']).toStringAsFixed(2)),
      plain('Fulfil By', 120,
          (d) => s(d.data()['shipByAt'] ?? d.data()['shipBy']),
          sort: true),
      SoColumn('Order Type', 100, (d) => text(type(d)),
          sort: type, text: type),
      if (stage == 'Ready to ship') ...[
        SoColumn(
            'Label',
            90,
            (d) => FilledButton(
                onPressed: () => _docs([d], DocKind.label),
                child: const Text('Label'))),
        SoColumn(
            'Invoice',
            100,
            (d) => OutlinedButton(
                onPressed: () => _docs([d], DocKind.invoice),
                child: const Text('Invoice'))),
      ],
      if (stage == 'Failed')
        SoColumn(
            'Reason',
            230,
            (d) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      text(_problem(d.data())),
                      if (_masterOf(d.data()) == null)
                        TextButton(
                            onPressed: () => _link(d.data()),
                            child: const Text('Link to Master SKU')),
                    ]),
            filter: 'Reason',
            text: (d) => _problem(d.data())),
    ];
  }

  void _push(Widget page) => Navigator.push(
      context,
      MaterialPageRoute<void>(
          builder: (_) => Scaffold(appBar: AppBar(), body: page)));

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: shipmentTabs.length,
        initialIndex: widget.initial,
        child: Scaffold(
          appBar: widget.embedded
              ? null
              : AppBar(title: const Text('Shipments')),
          body: QueryList(
            query: col('orders').where('status', whereIn: [
              'Pending', 'Ready to ship', 'Shipped',
              'Cancelled', 'RTO', 'Customer return'
            ]),
            builder: (context, docs) {
              final tabs = DefaultTabController.of(context);
              return AnimatedBuilder(
                animation: tabs,
                builder: (context, _) => _body(docs, tabs.index),
              );
            },
          ),
        ),
      );

  Widget _body(List<Doc> docs, int index) {
    final now = DateTime.now();
    final stage = shipmentTabs[index];
    final multi = multiOrders(docs.map((d) => d.data()));
    final values = _values(multi, now);
    bool passes(Map<String, dynamic> o) => _filters.entries
        .every((e) => values[e.key]!(o) == e.value);
    final mine = [
      for (final d in docs)
        if (passes(d.data())) d
    ];
    final list = [
      for (final d in mine)
        if (_inTab(d.data(), stage, now)) d
    ]..sort((a, b) => s(a.data()['date']).compareTo(s(b.data()['date'])));
    // Choices come from what is in this tab.
    final here = [
      for (final d in docs)
        if (_inTab(d.data(), stage, now)) d.data()
    ];
    final options = {
      for (final e in values.entries)
        e.key: ({for (final o in here) e.value(o)}..remove('')).toList()..sort()
    };
    final chosen = [
      for (final d in list)
        if (_picked.contains(d.id)) d
    ];
    final count = orderCount([for (final d in list) d.data()]);
    final actions = _actions(stage);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Shipments - $stage',
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w800)),
                    Text('$count Orders',
                        style: const TextStyle(color: AppColors.muted)),
                    OutlinedButton.icon(
                        onPressed: () => _moreFilters(options),
                        icon: const Icon(Icons.filter_alt_outlined, size: 18),
                        label: Text(_filters.isEmpty
                            ? 'More filters'
                            : 'More filters (${_filters.length})')),
                  ]),
              Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_sync > 0)
                      Pill(
                          'Last sync: ${DateFormat('h:mm a').format(DateTime.fromMillisecondsSinceEpoch(_sync))}',
                          AppColors.primary),
                    if (stage == 'Ready to ship')
                      OutlinedButton(
                          onPressed: () => showPickupOtc(context),
                          child: const Text('Pickup OTP')),
                    if (stage == 'Ready to ship')
                      OutlinedButton(
                          onPressed: chosen.isEmpty
                              ? null
                              : () async {
                                  await writeMany(
                                      chosen.map((d) => d.reference),
                                      {'manifest': today()});
                                  setState(_picked.clear);
                                },
                          child: const Text('Perform handover')),
                    if (stage == 'Manifest')
                      OutlinedButton(
                          onPressed: () => _push(const DispatchPage()),
                          child: const Text('Quick dispatch')),
                    if (stage == 'Pending putaway')
                      OutlinedButton(
                          onPressed: () => _push(const PutawayPage()),
                          child: const Text('Open putaway')),
                    PopupMenuButton<BulkAction<Doc>>(
                      enabled: chosen.isNotEmpty,
                      tooltip: chosen.isEmpty ? 'Tick orders first' : 'Actions',
                      onSelected: (a) async {
                        try {
                          if (await a.run(chosen) && mounted) {
                            setState(_picked.clear);
                          }
                        } catch (e) {
                          if (mounted) toast(context, 'Not done: $e');
                        }
                      },
                      itemBuilder: (_) => [
                        for (final a in actions)
                          PopupMenuItem(
                              value: a,
                              child: Row(children: [
                                Icon(a.icon, size: 18),
                                const SizedBox(width: 10),
                                Text(a.label),
                              ])),
                      ],
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 9),
                        decoration: BoxDecoration(
                            color: chosen.isEmpty
                                ? AppColors.muted.withValues(alpha: 0.5)
                                : AppColors.primary,
                            borderRadius: BorderRadius.circular(10)),
                        child: const Text('Actions ▾',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ]),
            ]),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            onTap: (_) => setState(_picked.clear),
            tabs: [
              for (final st in shipmentTabs)
                Tab(
                    text:
                        '$st (${orderCount([for (final d in mine) if (_inTab(d.data(), st, now)) d.data()])})')
            ]),
      ),
      Expanded(
        child: SoTable<Doc>(
          key: ValueKey(stage),
          rows: list,
          columns: _columns(stage, multi),
          keyOf: (d) => d.id,
          picked: _picked,
          onChanged: () => setState(() {}),
          filterOptions: options,
          filters: _filters,
          csvName: 'shipments-${stage.toLowerCase().replaceAll(' ', '-')}',
          onTap: (d) => Navigator.push(
              context,
              MaterialPageRoute<void>(
                  builder: (_) => OrderDetailPage(s(d.data()['orderId'])))),
        ),
      ),
    ]);
  }
}
