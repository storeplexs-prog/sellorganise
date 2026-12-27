import 'package:flutter/material.dart';

import '../ims/order_logic.dart' show fromApi;
import '../bulk.dart';
import '../data.dart';
import '../ui.dart';
import '../ims/files.dart';
import '../widgets.dart';
import 'order_table.dart';
import 'so_table.dart';
import 'camera_scan.dart';

/// The order IDs still to be scanned before the courier leaves.
List<String> toVerify(Iterable<Map<String, dynamic>> orders) => [
      for (final id in {
        for (final o in orders)
          if (s(o['status']) == 'Ready to ship') s(o['orderId'])
      })
        id
    ]..sort();

/// Order IDs typed or pasted together, without blanks or repeats.
List<String> splitIds(String text) => {
      for (final x in text.split(RegExp(r'[\s,;]+')))
        if (x.isNotEmpty) x
    }.toList();

/// Hands over every packed order of the chosen accounts in one go.
Future<void> quickDispatch(BuildContext context, List<Doc> docs) async {
  final counts = <String, int>{
    for (final a in {for (final d in docs) s(d.data()['account'])})
      a: orderCount(docs
          .map((d) => d.data())
          .where((o) => s(o['account']) == a))
  };
  if (counts.isEmpty) return toast(context, 'No packed orders to hand over');
  final chosen = counts.keys.toSet();
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, set) => AlertDialog(
        title: const Text('Quick dispatch'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final e in counts.entries)
                CheckboxListTile(
                  value: chosen.contains(e.key),
                  title: Text(e.key.isEmpty ? 'No account' : e.key),
                  subtitle: Text('${e.value} orders'),
                  onChanged: (v) => set(() => v == true
                      ? chosen.add(e.key)
                      : chosen.remove(e.key)),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: chosen.isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              child: const Text('Mark handed over')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  // Marketplace API orders turn Dispatched by the sync, at pickup.
  final hit = [
    for (final d in docs)
      if (chosen.contains(s(d.data()['account'])) && !fromApi(d.data()))
        d.reference
  ];
  await writeMany(hit, {'status': 'Shipped'});
  if (context.mounted) toast(context, 'Handed over ${hit.length} lines');
}

/// Scan every parcel while handing it to the courier. A scanned order is
/// marked dispatched; what stays on the list has not gone.
class DispatchPage extends StatefulWidget {
  const DispatchPage({super.key});

  @override
  State<DispatchPage> createState() => _DispatchPageState();
}

class _DispatchPageState extends State<DispatchPage> {
  static const _tabs = ['Unscanned', 'Scanned', 'Cancelled'];
  final _code = TextEditingController();
  final _focus = FocusNode();
  final _picked = <String>{};
  final _filters = <String, String>{};
  String _tab = 'Unscanned';
  DateTime _from = DateTime.now(), _to = DateTime.now();
  (bool, String)? _said;

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _handOver(Iterable<Doc> docs) async {
    for (final d in docs) {
      await d.reference.update(stamped({
        if (!fromApi(d.data())) 'status': 'Shipped',
        'dispatchChecked': true
      }));
    }
  }

  Future<void> _scan(List<Doc> docs, String raw) async {
    final code = raw.trim();
    _code.clear();
    _focus.requestFocus();
    if (code.isEmpty) return;
    final hit = [
      for (final d in docs)
        if (s(d.data()['status']) == 'Ready to ship' &&
            (s(d.data()['orderId']).toLowerCase() == code.toLowerCase() ||
                s(d.data()['tracking']).toLowerCase() == code.toLowerCase()))
          d
    ];
    if (hit.isEmpty) {
      setState(() => _said = (false, 'Not ready to ship: $code'));
      return;
    }
    await _handOver(hit);
    if (mounted) setState(() => _said = (true, 'Handed over: $code'));
  }

  /// Many IDs at once, one on each line (or with commas).
  Future<void> _bulk(List<Doc> docs) async {
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bulk add'),
        content: SizedBox(
          width: 420,
          child: TextField(
              controller: text,
              minLines: 6,
              maxLines: 12,
              autofocus: true,
              decoration: const InputDecoration(
                  hintText: 'Paste order or tracking IDs, one on each line')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Add to dispatch')),
        ],
      ),
    );
    if (ok != true) return;
    final ids = {for (final id in splitIds(text.text)) id.toLowerCase()};
    final hit = [
      for (final d in docs)
        if (s(d.data()['status']) == 'Ready to ship' &&
            (ids.contains(s(d.data()['orderId']).toLowerCase()) ||
                ids.contains(s(d.data()['tracking']).toLowerCase())))
          d
    ];
    await _handOver(hit);
    final found = {
      for (final d in hit) ...[
        s(d.data()['orderId']).toLowerCase(),
        s(d.data()['tracking']).toLowerCase()
      ]
    };
    final missed = ids.difference(found);
    if (mounted) {
      setState(() => _said = (
            missed.isEmpty,
            '${hit.length} handed over'
                '${missed.isEmpty ? '' : ', not found: ${missed.join(', ')}'}'
          ));
    }
  }

  /// Hand over by SKU: how many parcels of each are still here.
  Future<void> _skuWise(List<Doc> waiting) async {
    final bySku = <String, List<Doc>>{};
    for (final d in waiting) {
      (bySku[s(d.data()['sku'])] ??= []).add(d);
    }
    final sku = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('SKU wise'),
        children: [
          if (bySku.isEmpty)
            const Padding(
                padding: EdgeInsets.all(20),
                child: Text('Nothing left to hand over.')),
          for (final e in bySku.entries)
            ListTile(
              title: Text(e.key.isEmpty ? 'No SKU' : e.key),
              subtitle: Text('${e.value.length} parcel lines'),
              trailing: OutlinedButton(
                  onPressed: () => Navigator.pop(context, e.key),
                  child: const Text('Hand over all')),
            ),
        ],
      ),
    );
    if (sku == null || !mounted) return;
    if (!await confirm(context,
        'Mark all ${bySku[sku]!.length} lines of this SKU handed over?')) {
      return;
    }
    await _handOver(bySku[sku]!);
  }

  /// The ticked parcels, handed over without scanning each one.
  Future<void> _markPicked(List<Doc> rows) async {
    final hit = [
      for (final d in rows)
        if (_picked.contains(d.id)) d
    ];
    if (hit.isEmpty ||
        !await confirm(
            context, 'Mark ${hit.length} ticked lines as handed over?')) {
      return;
    }
    await _handOver(hit);
    if (mounted) setState(_picked.clear);
  }

  String _sub(Doc d, List<Doc> all) {
    var i = 0;
    for (final x in all) {
      if (s(x.data()['orderId']) != s(d.data()['orderId'])) continue;
      i++;
      if (x.id == d.id) break;
    }
    return '$i';
  }

  List<SoColumn<Doc>> _columns(List<Doc> all) {
    SoColumn<Doc> col(
            String title, double width, String Function(Doc) value,
            {String? filter, bool bold = false}) =>
        SoColumn(title, width, (d) => cellText(value(d), bold: bold),
            sort: value, text: value, filter: filter);
    return [
      col('Order ID', 190, (d) => s(d.data()['orderId']), bold: true),
      col('Sub order', 80, (d) => _sub(d, all)),
      col('Tracking ID', 150, (d) => s(d.data()['tracking'])),
      col('Channel', 180, (d) => s(d.data()['account']), filter: 'Channel'),
      col('Courier', 130, (d) => s(d.data()['courier']), filter: 'Courier'),
      col(
          'Product / SKU',
          220,
          (d) =>
              '${s(d.data()['sku'])}\nQty: ${n(d.data()['qty']).toStringAsFixed(0)}'),
      col('Picklist', 120, (d) => s(d.data()['picklist'])),
      col('Dispatch by', 100, (d) => s(d.data()['shipBy'])),
      SoColumn('Status', 100, (d) => Align(
          alignment: Alignment.centerLeft,
          child: Pill(
              _tab,
              _tab == 'Scanned'
                  ? AppColors.green
                  : _tab == 'Cancelled'
                      ? AppColors.red
                      : AppColors.amber))),
    ];
  }

  @override
  Widget build(BuildContext context) => QueryList(
        query: col('orders').where('status',
            whereIn: ['Ready to ship', 'Shipped', 'Cancelled']),
        builder: (context, all) {
          final from = ymd(_from), to = ymd(_to);
          final day = from == to ? to : '$from to $to';
          bool within(String d) =>
              d.compareTo(from) >= 0 && d.compareTo(to) <= 0;
          bool inTab(Map<String, dynamic> o, String tab) {
            final by = s(o['shipBy']);
            return switch (tab) {
              'Unscanned' => s(o['status']) == 'Ready to ship' &&
                  (by.isEmpty || by.compareTo(to) <= 0),
              'Scanned' => s(o['status']) == 'Shipped' &&
                  o['dispatchChecked'] == true &&
                  within(dayOfTime(o['tDispatched'])),
              _ => s(o['status']) == 'Cancelled' &&
                  (within(by) || within(dayOfTime(o['tCancelled']))),
            };
          }

          final lists = {
            for (final t in _tabs)
              t: [for (final d in all) if (inTab(d.data(), t)) d]
          };
          int count(String t) => orderCount(lists[t]!.map((d) => d.data()));
          final options = {
            'Channel':
                {for (final d in lists[_tab]!) s(d.data()['account'])}.toList(),
            'Courier':
                {for (final d in lists[_tab]!) s(d.data()['courier'])}.toList(),
          };
          final rows = [
            for (final d in lists[_tab]!)
              if ((_filters['Channel'] == null ||
                      s(d.data()['account']) == _filters['Channel']) &&
                  (_filters['Courier'] == null ||
                      s(d.data()['courier']) == _filters['Courier']))
                d
          ];
          return LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PageHead('Dispatch Verification', actions: [
                        OutlinedButton.icon(
                            onPressed: () async {
                              final r = await showDateRangePicker(
                                  context: context,
                                  initialDateRange:
                                      DateTimeRange(start: _from, end: _to),
                                  firstDate: DateTime(2024),
                                  lastDate: DateTime(2035));
                              if (r != null) {
                                setState(() {
                                  _from = r.start;
                                  _to = r.end;
                                  _picked.clear();
                                });
                              }
                            },
                            icon: const Icon(Icons.calendar_today, size: 16),
                            label: Text(day)),
                        OutlinedButton.icon(
                            onPressed: () =>
                                giveSheet(context, 'dispatch-$day.xlsx', [
                                  [
                                    'Order ID', 'Account', 'SKU', 'Courier',
                                    'Tracking ID', 'State'
                                  ],
                                  for (final t in _tabs)
                                    for (final d in lists[t]!)
                                      [
                                        d.data()['orderId'],
                                        d.data()['account'],
                                        d.data()['sku'],
                                        d.data()['courier'],
                                        d.data()['tracking'],
                                        t
                                      ],
                                ]),
                            icon: const Icon(Icons.download, size: 16),
                            label: const Text('Export')),
                      ]),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Wrap(spacing: 10, runSpacing: 10, children: [
                          StatCard(
                              label: 'Total shipments',
                              value:
                                  '${_tabs.fold<int>(0, (a, t) => a + count(t))}',
                              width: 160),
                          for (final t in _tabs)
                            StatCard(
                                label: t, value: '${count(t)}', width: 160),
                        ]),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                        child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SizedBox(
                                width: 300,
                                child: TextField(
                                  controller: _code,
                                  focusNode: _focus,
                                  autofocus: true,
                                  onSubmitted: (v) => _scan(all, v),
                                  decoration: InputDecoration(
                                      isDense: true,
                                      suffixIcon: cameraButton(
                                          context, (v) => _scan(all, v)),
                                      prefixIcon:
                                          const Icon(Icons.qr_code_scanner),
                                      hintText: 'Scan tracking ID'),
                                ),
                              ),
                              OutlinedButton.icon(
                                  onPressed: () => _bulk(all),
                                  icon: const Icon(Icons.add_box_outlined,
                                      size: 18),
                                  label: const Text('Bulk add')),
                              OutlinedButton.icon(
                                  onPressed: () =>
                                      _skuWise(lists['Unscanned']!),
                                  icon: const Icon(Icons.add_box_outlined,
                                      size: 18),
                                  label: const Text('SKU wise')),
                              if (_tab == 'Unscanned' && _picked.isNotEmpty)
                                FilledButton.icon(
                                    onPressed: () => _markPicked(rows),
                                    icon: const Icon(Icons.done_all, size: 18),
                                    label: const Text('Mark as scanned')),
                              for (final t in _tabs)
                                ChoiceChip(
                                    label: Text('$t (${count(t)})'),
                                    selected: _tab == t,
                                    onSelected: (_) => setState(() {
                                          _tab = t;
                                          _picked.clear();
                                          _filters.clear();
                                        })),
                              if (_said != null)
                                Text(_said!.$2,
                                    style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: _said!.$1
                                            ? AppColors.green
                                            : AppColors.red)),
                            ]),
                      ),
                      SizedBox(
                        height: box.maxHeight - 300 < 480
                            ? 480
                            : box.maxHeight - 300,
                        child: SoTable<Doc>(
                          rows: rows,
                          columns: _columns(all),
                          keyOf: (d) => d.id,
                          picked: _picked,
                          onChanged: () => setState(() {}),
                          filterOptions: options,
                          filters: _filters,
                          csvName: 'dispatch',
                        ),
                      ),
                    ]),
            ),
          );
        },
      );
}
