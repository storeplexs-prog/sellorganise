import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../bulk.dart';
import '../data.dart';
import '../ims/logic.dart';
import '../ui.dart';
import '../widgets.dart';
import 'order_detail_page.dart';
import 'return_otc.dart';
import 'so_table.dart';
import '../listing_photo.dart';
import 'camera_scan.dart';

const returnTabs = [
  'Open', 'Unscanned', 'Scanned', 'Overdue', 'Claim raised'
];

/// Came back, or is on its way back.
bool isReturn(Map<String, dynamic> o) =>
    s(o['status']) == 'RTO' ||
    s(o['status']) == 'Customer return' ||
    s(o['retType']).isNotEmpty;

/// Whether a return belongs under one of the tabs.
bool inReturnTab(Map<String, dynamic> o, String tab, DateTime now) {
  if (!isReturn(o)) return false;
  final scanned = s(o['received']).isNotEmpty;
  final claim = s(o['claim']).isNotEmpty;
  final open = !scanned && !claim;
  // The marketplace says it has reached you.
  final arrived = s(o['status']) == 'RTO' ||
      s(o['status']) == 'Customer return' ||
      s(o['retState']).toLowerCase().contains('complet');
  return switch (tab) {
    // Still coming, the same as the marketplace panel counts them.
    'Open' => open && !arrived,
    // Arrived, nobody scanned it yet.
    'Unscanned' => open && arrived,
    'Scanned' => scanned,
    'Overdue' => isOverdue(o, now),
    _ => claim,
  };
}

/// Marking a parcel as scanned; one still on the way has now arrived.
Map<String, dynamic> scanned(Map<String, dynamic> o) => {
      'received': today(),
      if (s(o['status']) != 'RTO' && s(o['status']) != 'Customer return')
        'status': s(o['retType']) == 'Courier Return'
            ? 'RTO'
            : 'Customer return',
    };

/// Whether a wrong "received" can be taken back: not once a putaway list has
/// put the piece on a shelf, or it was noted as damaged.
bool canUnscan(Map<String, dynamic> o) =>
    s(o['received']).isNotEmpty &&
    s(o['putaway']).isEmpty &&
    s(o['putawayList']).isEmpty &&
    o['damaged'] != true;

/// Takes back a wrong "received". Unless the marketplace itself says the
/// parcel arrived, the order goes back to where it was, still on the way; the
/// stock that was added is then taken out again by itself.
Map<String, dynamic> unscanned(Map<String, dynamic> o) => {
      'received': '',
      if (!s(o['retState']).toLowerCase().contains('complet') &&
          s(o['retState']).isNotEmpty)
        'status': s(o['retType']) == 'Courier Return' ? 'Shipped' : 'Delivered',
    };

/// Returns still not received this many days after the order date.
const int overdueDays = 30;

bool isOverdue(Map<String, dynamic> o, DateTime now) {
  final date = parseDate(s(o['retDate']).isNotEmpty ? o['retDate'] : o['date']);
  return returnTab(o) == 'Open' &&
      date != null &&
      now.difference(date).inDays > overdueDays;
}

/// Which tab a returned order sits in, or null when it is not a return.
String? returnTab(Map<String, dynamic> o) {
  if (!isReturn(o)) return null;
  if (s(o['claim']).isNotEmpty) return 'Claim raised';
  return s(o['received']).isEmpty ? 'Open' : 'Received';
}

class ReturnsPage extends StatefulWidget {
  const ReturnsPage({super.key});

  @override
  State<ReturnsPage> createState() => _ReturnsPageState();
}

class _ReturnsPageState extends State<ReturnsPage> {
  final _picked = <String>{};
  final _filters = <String, String>{};
  final _code = TextEditingController();
  String _find = '';
  Map<String, Msku> _masters = const {};
  Map<String, String> _links = const {};

  /// Returns by status, and ones still on the way.
  List<Doc>? _arrived, _coming;
  Object? _error;
  final _subs = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    void fail(Object e) {
      if (mounted) setState(() => _error = e);
    }

    _subs.add(col('orders')
        .where('status', whereIn: ['RTO', 'Customer return'])
        .snapshots()
        .listen((q) => setState(() => _arrived = q.docs), onError: fail));
    _subs.add(col('orders')
        .where('retType', whereIn: ['Courier Return', 'Customer Return'])
        .snapshots()
        .listen((q) => setState(() => _coming = q.docs), onError: fail));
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
      if (mounted) toast(context, 'Products not loaded: $e');
    }
  }

  @override
  void dispose() {
    for (final x in _subs) {
      x.cancel();
    }
    _code.dispose();
    super.dispose();
  }

  String _type(Map<String, dynamic> o) => s(o['retType']).isNotEmpty
      ? s(o['retType'])
      : s(o['status']) == 'RTO'
          ? 'Courier Return'
          : 'Customer Return';

  /// Finds one return by order ID or tracking ID and marks it scanned.
  Future<void> _receive(List<Doc> docs, String raw) async {
    final code = raw.trim().toLowerCase();
    if (code.isEmpty) return;
    final hit = [
      for (final d in docs)
        if ((s(d.data()['orderId']).toLowerCase() == code ||
                s(d.data()['retTracking']).toLowerCase() == code) &&
            s(d.data()['received']).isEmpty)
          d
    ];
    if (hit.isEmpty) {
      toast(context, 'No return waiting with ID $raw');
      return;
    }
    try {
      for (final d in hit) {
        await d.reference.update(stamped(scanned(d.data())));
      }
      if (mounted) toast(context, 'Scanned $raw');
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    }
  }

  Future<void> _scan(List<Doc> docs) async {
    final code = TextEditingController();
    final focus = FocusNode();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Scan & receive'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            inlineCamera((v) => _receive(docs, v)),
            TextField(
            controller: code,
            focusNode: focus,
            autofocus: !hasCamera,
            decoration: InputDecoration(
                prefixIcon: const Icon(Icons.qr_code_scanner),
                hintText: 'Scan order ID or tracking ID'),
            onSubmitted: (v) async {
              code.clear();
              focus.requestFocus();
              await _receive(docs, v);
            },
          ),
          ]),
        ),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'))
        ],
      ),
    );
  }

  Future<void> _claim(List<Doc> r) async {
    final ticket = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Claim raised for ${r.length}'),
        content: TextField(
            controller: ticket,
            autofocus: true,
            decoration:
                const InputDecoration(labelText: 'Claim ticket ID (optional)')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    await writeMany(r.map((d) => d.reference), {
      'claim': today(),
      if (ticket.text.trim().isNotEmpty) 'claimTicket': ticket.text.trim(),
    });
  }

  /// Flipkart has no claim API, so this takes you to the panel with the
  /// order IDs copied, then keeps the ticket here.
  Future<void> _claimOnFlipkart(List<Doc> r) async {
    final ids = {for (final d in r) s(d.data()['orderId'])}.join(', ');
    await Clipboard.setData(ClipboardData(text: ids));
    if (!mounted) return;
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Claim on Flipkart'),
        content: SelectableText('Copied: $ids\n\n'
            '1. Open the seller panel.\n'
            '2. Returns > Completed > Claim SPF.\n'
            '3. Add photos of the label and the problem, then submit.\n\n'
            'Claim within 14 days of getting the parcel.'),
        actions: [
          TextButton(
              onPressed: () => launchUrl(
                  Uri.parse('https://seller.flipkart.com/'),
                  mode: LaunchMode.externalApplication),
              child: const Text('Open seller panel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('I submitted it')),
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Close')),
        ],
      ),
    );
    if (save == true) await _claim(r);
  }

  Future<void> _damaged(List<Doc> r) async {
    if (!await confirm(context, 'Mark ${r.length} returns damaged?')) return;
    await writeMany(r.map((d) => d.reference),
        {'status': 'Customer return', 'damaged': true, 'received': today()});
  }

  Future<void> _timeline(Map<String, dynamic> o) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Return timeline'),
          content: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final (name, date) in [
                ('Order placed', s(o['date'])),
                ('Return approved', s(o['retDate'])),
                (s(o['retState']), s(o['retDate'])),
                ('Scanned', s(o['received'])),
                ('Put away', s(o['putaway'])),
                ('Claim raised', s(o['claim'])),
              ])
                if (name.isNotEmpty && date.isNotEmpty)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.notifications_none,
                        color: AppColors.primary),
                    title: Text(name),
                    subtitle: Text(date),
                  ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'))
          ],
        ),
      );

  List<SoColumn<Doc>> _columns(String tab) {
    Widget text(String v) => Text(v.isEmpty ? '—' : v,
        style: const TextStyle(fontSize: 12.5));
    SoColumn<Doc> plain(String title, double width,
            String Function(Map<String, dynamic>) get,
            {String? filter, bool sort = false}) =>
        SoColumn(title, width, (d) => text(get(d.data())),
            text: (d) => get(d.data()),
            filter: filter,
            sort: sort ? (d) => get(d.data()) : null);
    return [
      plain('Channel', 130, (o) => s(o['account']), filter: 'Channel'),
      SoColumn(
          'Order ID',
          240,
          (d) => Row(children: [
                ListingPhoto(s(d.data()['account']), s(d.data()['sku']), size: 44),
                const SizedBox(width: 8),
                Expanded(child: text(s(d.data()['orderId']))),
              ]),
          text: (d) => s(d.data()['orderId']),
          sort: (d) => s(d.data()['orderId'])),
      plain('Tracking ID', 150, (o) => s(o['retTracking'])),
      plain('Logistics Partner', 140,
          (o) => s(o['retCourier'] ?? o['courier']),
          filter: 'Logistics partner'),
      plain('SKU', 250, (o) => s(o['sku'])),
      SoColumn(
          'Amount',
          90,
          (d) => text(
              n(d.data()['amount']) > 0 ? rs(n(d.data()['amount'])) : ''),
          sort: (d) => n(d.data()['amount']),
          text: (d) => n(d.data()['amount']).toStringAsFixed(2)),
      SoColumn(
          'Return Type',
          220,
          (d) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                text(_type(d.data())),
                Text('Reason: ${s(d.data()['retReason'])}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11.5, color: AppColors.muted)),
              ]),
          filter: 'Return type',
          text: (d) => '${_type(d.data())} ${s(d.data()['retReason'])}'.trim()),
      plain('Quantity', 80, (o) => n(o['qty']).toStringAsFixed(0)),
      if (tab == 'Claim raised')
        plain('Claim Ticket ID', 140, (o) => s(o['claimTicket']))
      else if (tab == 'Scanned')
        plain('Received Date', 130, (o) => s(o['received']), sort: true)
      else
        plain('Return Approved Date', 160, (o) => s(o['retDate']), sort: true),
      SoColumn(
          '',
          48,
          (d) => PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 18),
                onSelected: (v) async {
                  switch (v) {
                    case 'time':
                      await _timeline(d.data());
                    case 'got':
                      await d.reference.update(stamped(scanned(d.data())));
                    case 'notgot':
                      if (await confirm(context,
                          'Mark ${s(d.data()['orderId'])} as not received?')) {
                        // Not stamped: the old dispatch time stays.
                        await d.reference.update(unscanned(d.data()));
                      }
                    case 'claim':
                      await _claim([d]);
                    case 'fkclaim':
                      await _claimOnFlipkart([d]);
                    case 'bad':
                      await _damaged([d]);
                    case 'order':
                      await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                              builder: (_) =>
                                  OrderDetailPage(s(d.data()['orderId']))));
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                      value: 'time', child: Text('Return timeline')),
                  if (s(d.data()['received']).isEmpty)
                    const PopupMenuItem(
                        value: 'got', child: Text('Mark received')),
                  if (canUnscan(d.data()))
                    const PopupMenuItem(
                        value: 'notgot', child: Text('Not received (undo)')),
                  if (s(d.data()['claim']).isEmpty &&
                      s(d.data()['account']).startsWith('Flipkart'))
                    const PopupMenuItem(
                        value: 'fkclaim', child: Text('Claim on Flipkart')),
                  if (s(d.data()['claim']).isEmpty)
                    const PopupMenuItem(
                        value: 'claim', child: Text('Claim raised')),
                  const PopupMenuItem(value: 'bad', child: Text('Damaged')),
                  const PopupMenuItem(
                      value: 'order', child: Text('Order details')),
                ],
              )),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Center(child: Text('Could not load: $_error'));
    if (_arrived == null || _coming == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final docs = {
      for (final d in [..._arrived!, ..._coming!])
        if (!isGhost(d.data())) d.id: d
    }.values.toList();
    return DefaultTabController(
      length: returnTabs.length,
      child: Builder(builder: (context) {
        final tabs = DefaultTabController.of(context);
        return AnimatedBuilder(
            animation: tabs,
            builder: (context, _) => _body(docs, returnTabs[tabs.index]));
      }),
    );
  }

  Widget _body(List<Doc> docs, String tab) {
    final now = DateTime.now();
    final values = <String, String Function(Map<String, dynamic>)>{
      'Channel': (o) => s(o['account']),
      'Logistics partner': (o) => s(o['retCourier'] ?? o['courier']),
      'Return type': _type,
    };
    bool passes(Map<String, dynamic> o) =>
        _filters.entries.every((e) => values[e.key]!(o) == e.value) &&
        '${s(o['orderId'])} ${s(o['sku'])} ${s(o['retTracking'])}'
            .toLowerCase()
            .contains(_find);
    final mine = [
      for (final d in docs)
        if (passes(d.data())) d
    ];
    final list = [
      for (final d in mine)
        if (inReturnTab(d.data(), tab, now)) d
    ]..sort((a, b) => s(b.data()['retDate']).compareTo(s(a.data()['retDate'])));
    final chosen = [
      for (final d in list)
        if (_picked.contains(d.id)) d
    ];
    Future<void> run(Future<void> Function() job) async {
      try {
        await job();
        if (mounted) setState(_picked.clear);
      } catch (e) {
        if (mounted) toast(context, 'Not saved: $e');
      }
    }

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              const Text('Returns',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 250,
                      child: TextField(
                        controller: _code,
                        decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'Enter order ID / tracking'),
                        onChanged: (v) => setState(() {
                          _find = v.trim().toLowerCase();
                          _picked.clear();
                        }),
                      ),
                    ),
                    FilledButton.icon(
                        onPressed: () => _scan(docs),
                        icon: const Icon(Icons.qr_code_scanner, size: 18),
                        label: const Text('Scan & receive')),
                    OutlinedButton(
                        onPressed: () => showPickupOtc(context),
                        child: const Text('Pickup OTP')),
                    OutlinedButton(
                        onPressed: () => showReturnOtc(context, end: false),
                        child: const Text('Generate start OTC')),
                    OutlinedButton(
                        onPressed: () => showReturnOtc(context, end: true),
                        child: const Text('Returns OTP')),
                    if (chosen.isNotEmpty) ...[
                      OutlinedButton(
                          onPressed: () => run(() async {
                                for (final d in chosen) {
                                  await d.reference
                                      .update(stamped(scanned(d.data())));
                                }
                              }),
                          child: Text('Mark received (${chosen.length})')),
                      if (chosen.every((d) =>
                          s(d.data()['account']).startsWith('Flipkart')))
                        OutlinedButton(
                            onPressed: () =>
                                run(() => _claimOnFlipkart(chosen)),
                            child: const Text('Claim on Flipkart')),
                      OutlinedButton(
                          onPressed: () => run(() => _claim(chosen)),
                          child: const Text('Claim raised')),
                      OutlinedButton(
                          onPressed: () => run(() => _damaged(chosen)),
                          child: const Text('Damaged')),
                    ],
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
              for (final t in returnTabs)
                Tab(
                    text:
                        '$t (${orderCount([for (final d in mine) if (inReturnTab(d.data(), t, now)) d.data()])})')
            ]),
      ),
      Expanded(
        child: SoTable<Doc>(
          key: ValueKey(tab),
          rows: list,
          columns: _columns(tab),
          keyOf: (d) => d.id,
          picked: _picked,
          onChanged: () => setState(() {}),
          filterOptions: {
            for (final e in values.entries)
              e.key: ({for (final d in docs) e.value(d.data())}..remove(''))
                  .toList()
                ..sort()
          },
          filters: _filters,
          csvName: 'returns-${tab.toLowerCase().replaceAll(' ', '-')}',
        ),
      ),
    ]);
  }
}
