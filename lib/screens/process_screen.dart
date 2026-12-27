import 'package:flutter/material.dart';

import '../bulk.dart';
import '../data.dart';
import '../ims/files.dart';
import '../ims/logic.dart';
import '../ui.dart';
import '../widgets.dart';
import 'flipkart_labels.dart';
import 'invi_extras.dart';
import 'ops_board.dart';
import 'putaway_page.dart' show putawayTab;
import 'pick_settings.dart';
import 'tasks_screen.dart' show AccountFilter;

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
  ...stages, 'Pending putaway', 'Upcoming', 'Failed', 'Cancelled'
];

/// Order field -> the choice that means "no filter".
const moreFilters = {
  'payment': 'Any payment',
  'state': 'All states',
  'pincode': 'All pincodes',
  'courier': 'All couriers',
};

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
  String _account = allAccounts;
  String _find = '';
  String _qty = qtyFilters.first;
  String _date = dateFilters.first;
  String _category = 'All categories';
  final _more = <String, String>{};
  final _picked = <String>{};
  Map<String, Msku> _masters = const {};
  Map<String, String> _links = const {};
  final _code = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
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

  /// What the stock says about one order.
  String _stock(Map<String, dynamic> o) {
    final sku = s(o['sku']).trim();
    final linked = _links['${s(o['account'])}|$sku'.toLowerCase()];
    final code = (linked ?? '').isNotEmpty ? linked : findCode(sku, _masters.keys);
    final m = code == null ? null : _masters[code];
    if (m == null) return 'SKU not linked';
    final have = sellable(m, _masters, const {});
    if (have == null) return 'Stock not counted';
    return have < n(o['qty']) ? 'Only $have in stock' : 'In stock: $have';
  }

  String _categoryOf(Map<String, dynamic> o) {
    final sku = s(o['sku']).trim();
    final linked = _links['${s(o['account'])}|$sku'.toLowerCase()];
    final code =
        (linked ?? '').isNotEmpty ? linked : findCode(sku, _masters.keys);
    return _masters[code]?.category ?? '';
  }

  Widget _choice(String value, List<String> all, ValueChanged<String> pick) =>
      SizedBox(
        width: 170,
        child: DropdownButtonFormField<String>(
          value: value,
          isExpanded: true,
          items: [
            for (final v in all)
              DropdownMenuItem(
                  value: v, child: Text(v, overflow: TextOverflow.ellipsis))
          ],
          onChanged: (v) => setState(() {
            pick(v!);
            _picked.clear();
          }),
        ),
      );

  /// What moves an order from [stage] to the next one.
  (String, Map<String, dynamic>)? _next(String stage) => switch (stage) {
        'New' => ('Mark picked', {'picked': true}),
        'Picked' => ('Mark packed', {'status': 'Ready to ship'}),
        'Ready to ship' => ('Add to manifest', {'manifest': today()}),
        'Manifest' => ('Mark dispatched', {'status': 'Shipped'}),
        _ => null,
      };

  /// Scan or type an order ID to pack it.
  Future<void> _scan(List<Doc> mine, String code) async {
    final k = code.trim().toLowerCase();
    if (k.isEmpty) return;
    final hit = [
      for (final d in mine)
        if (s(d.data()['orderId']).toLowerCase() == k &&
            s(d.data()['status']) == 'Pending')
          d
    ];
    if (hit.isEmpty) {
      toast(context, 'No order waiting to be packed with ID $code');
      return;
    }
    await writeMany(hit.map((d) => d.reference), {'status': 'Ready to ship'});
    if (mounted) {
      toast(context, 'Packed: ${[for (final d in hit) s(d.data()['sku'])].join(', ')}');
    }
  }

  @override
  Widget build(BuildContext context) => AccountsBuilder(
        builder: (context, accounts) => DefaultTabController(
          length: shipmentTabs.length,
          initialIndex: widget.initial,
          child: Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: !widget.embedded,
              toolbarHeight: widget.embedded ? 0 : kToolbarHeight,
              title: widget.embedded ? null : const Text('Process orders'),
              bottom: TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [for (final st in shipmentTabs) Tab(text: st)]),
            ),
            body: QueryList(
              query: col('orders')
                  .where('status', whereIn: [
                'Pending', 'Ready to ship', 'Shipped',
                'Cancelled', 'RTO', 'Customer return'
              ]),
              builder: (context, docs) {
                final multi = multiOrders(docs.map((d) => d.data()));
                final now = DateTime.now();
                final categories = {
                  'All categories',
                  _category,
                  for (final m in _masters.values)
                    if (m.category.isNotEmpty) m.category
                }.toList();
                final extra = {
                  for (final k in moreFilters.keys)
                    k: {
                      for (final d in docs)
                        if (s(d.data()[k]).isNotEmpty) s(d.data()[k])
                    }.toList()
                      ..sort()
                };
                final mine = [
                  for (final d in docs)
                    if ((_account == allAccounts ||
                            s(d.data()['account']) == _account) &&
                        '${s(d.data()['orderId'])} ${s(d.data()['sku'])}'
                            .toLowerCase()
                            .contains(_find) &&
                        (_qty == qtyFilters.first ||
                            multi.contains(s(d.data()['orderId'])) ==
                                (_qty == 'Multi qty')) &&
                        dateMatches(_date, s(d.data()['date']), now) &&
                        _more.entries
                            .every((e) => s(d.data()[e.key]) == e.value) &&
                        (_category == 'All categories' ||
                            _categoryOf(d.data()) == _category))
                      d
                ]..sort((a, b) => s(a.data()['date']).compareTo(s(b.data()['date'])));
                return Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                    child: Wrap(spacing: 8, runSpacing: 8, children: [
                      AccountFilter(
                          accounts: accounts,
                          value: _account,
                          onChanged: (v) => setState(() {
                                _account = v;
                                _picked.clear();
                              })),
                      SizedBox(
                        width: 220,
                        child: TextField(
                          decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.filter_list),
                              hintText: 'Filter by SKU or order ID'),
                          onChanged: (v) => setState(() {
                            _find = v.trim().toLowerCase();
                            _picked.clear();
                          }),
                        ),
                      ),
                      OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) => const FlipkartLabelsPage())),
                          icon: const Icon(Icons.receipt_long, size: 18),
                          label: const Text('Flipkart labels')),
                      _choice(_qty, qtyFilters, (v) => _qty = v),
                      _choice(_date, dateFilters, (v) => _date = v),
                      _choice(_category, categories, (v) => _category = v),
                      for (final e in moreFilters.entries)
                        if (extra[e.key]!.isNotEmpty || _more[e.key] != null)
                          _choice(
                              _more[e.key] ?? e.value,
                              {
                                e.value,
                                if (_more[e.key] != null) _more[e.key]!,
                                ...extra[e.key]!
                              }.toList(),
                              (v) => v == e.value
                                  ? _more.remove(e.key)
                                  : _more[e.key] = v),
                      SizedBox(
                        width: 260,
                        child: TextField(
                          controller: _code,
                          focusNode: _focus,
                          decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.qr_code_scanner),
                              hintText: 'Scan or type order ID to pack'),
                          onSubmitted: (v) async {
                            _code.clear();
                            _focus.requestFocus();
                            await _scan(mine, v);
                          },
                        ),
                      ),
                    ]),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                        'This updates the app and stock. Pack and confirm on the marketplace too.',
                        style: TextStyle(color: AppColors.muted, fontSize: 12)),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: TabBarView(
                        children: [
                      for (final st in shipmentTabs) _list(mine, st)
                    ]),
                  ),
                ]);
              },
            ),
          ),
        ),
      );

  Widget _list(List<Doc> all, String stage) {
    final now = DateTime.now();
    final list = [
      for (final d in all)
        if (switch (stage) {
          'Pending putaway' => putawayTab(d.data()) == 'Pending',
          'Upcoming' => stageOf(d.data()) == 'New' &&
              s(d.data()['shipBy']).compareTo(ymd(now)) > 0,
          'Failed' => stageOf(d.data()) == 'New' &&
              !_stock(d.data()).startsWith('In stock'),
          'Cancelled' => s(d.data()['status']) == 'Cancelled',
          _ => stageOf(d.data()) == stage,
        })
          d
    ];
    if (list.isEmpty) return const EmptyState('No orders at this stage.',
        hint: 'Upload or sync orders to see them here.');
    final next = _next(stage);
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      BulkBar<Doc>(
        rows: list,
        keyOf: (d) => d.id,
        picked: _picked,
        onChanged: () => setState(() {}),
        actions: [
          if (stage == 'New')
            BulkAction('Make picklist', Icons.playlist_add, (r) async {
              final id = 'PL-${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
              await writeMany(r.map((d) => d.reference), {'picklist': id});
              if (mounted) toast(context, 'Picklist $id made');
              return true;
            }),
          if (next != null)
            BulkAction(next.$1, Icons.check, (r) async {
              await writeMany(r.map((d) => d.reference), next.$2);
              return true;
            }),
          BulkAction('Pick list', Icons.download, (r) async {
            await givePickList(context, r.map((d) => d.data()).toList());
            return false;
          }),
          BulkAction('Manifest sheet', Icons.assignment_outlined, (r) async {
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
            return false;
          }),
        ],
      ),
      for (final (i, d) in list.indexed)
        Appear(
          key: ValueKey(d.id),
          order: i,
          child: Pickable(
            id: d.id,
            picked: _picked,
            onChanged: () => setState(() {}),
            child: Card(
              margin: const EdgeInsets.fromLTRB(4, 4, 16, 4),
              child: ListTile(
                title: Text('${s(d.data()['sku'])} × ${n(d.data()['qty']).toStringAsFixed(0)}'),
                subtitle: Text([
                  s(d.data()['orderId']),
                  s(d.data()['account']),
                  if (_categoryOf(d.data()).isNotEmpty) _categoryOf(d.data()),
                  if (n(d.data()['amount']) > 0) rs(n(d.data()['amount'])),
                  if (s(d.data()['payment']).isNotEmpty) s(d.data()['payment']),
                  if (s(d.data()['shipBy']).isNotEmpty)
                    'Ship by ${s(d.data()['shipBy'])}',
                  n(d.data()['qty']) > 1 ? 'Multi qty' : 'Single qty',
                  if (next != null) _stock(d.data()),
                ].join(' · ')),
                trailing: next == null
                    ? null
                    : TextButton(
                        onPressed: () => d.reference.update(next.$2),
                        child: Text(next.$1)),
              ),
            ),
          ),
        ),
    ]);
  }
}
