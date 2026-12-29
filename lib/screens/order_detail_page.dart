import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data.dart';
import '../label_docs.dart';
import '../label_store.dart';
import '../ims/logic.dart';
import '../otp.dart' show mailService;
import '../ui.dart';
import '../widgets.dart';
import 'flipkart_actions.dart';
import 'ops_board.dart' show stageOf;
import '../listing_photo.dart';

/// Everything about one order: its details, label and invoice.
/// [id] is an order ID or a tracking ID.
class OrderDetailPage extends StatefulWidget {
  const OrderDetailPage(this.id, {super.key});
  final String id;

  @override
  State<OrderDetailPage> createState() => _OrderDetailPageState();
}

/// '26 Dec 2026, 4:54 pm' from the milliseconds saved with a step.
String stepTime(Object? at) {
  if (at == null) return '';
  final d = at is Timestamp
      ? at.toDate()
      : n(at) > 0
          ? DateTime.fromMillisecondsSinceEpoch(n(at).toInt())
          : null;
  return d == null ? '' : DateFormat('d MMM yyyy, h:mm a').format(d);
}

/// A shown step time as a moment, to put steps in order. Text that is not a
/// time (a plain date) is read as a date; anything else goes last.
DateTime stepOrder(String shown) {
  try {
    return DateFormat('d MMM yyyy, h:mm a').parse(shown);
  } on FormatException {
    return DateTime.tryParse(shown) ?? DateTime(9999);
  }
}

/// Whether any work on this order was done in SellOrganise (picklist,
/// packing, manifest or scan check).
bool doneBySellOrganise(Iterable<Map<String, dynamic>> lines) => lines.any(
    (o) =>
        ['batch', 'picklist', 'manifest', 'verified', 'auto', 'picked']
            .any((k) => o[k] != null && o[k] != false && s(o[k]).isNotEmpty));

/// Fades and slides its child in, a little later for each [step].
class _Rise extends StatelessWidget {
  const _Rise(this.step, this.child);
  final int step;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 420 + step * 140),
        curve: Curves.easeOutCubic,
        child: child,
        builder: (context, v, child) => Opacity(
            opacity: v,
            child: Transform.translate(
                offset: Offset(0, (1 - v) * 24), child: child)),
      );
}

/// The top band: our logo, the selling account and whether the order was
/// handled in SellOrganise.
class _Banner extends StatelessWidget {
  const _Banner(this.account, this.orderId, this.ours);
  final String account, orderId;
  final bool ours;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
                colors: [AppColors.side, AppColors.primary])),
        child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 12,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.elasticOut,
                  builder: (context, v, child) =>
                      Transform.scale(scale: v, child: child),
                  child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14)),
                      child: const LogoMark(size: 36)),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(account.isEmpty ? 'Unknown account' : account,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w800)),
                        Text(orderId,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12.5)),
                      ]),
                ),
              ]),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 1200),
                curve: Curves.elasticOut,
                builder: (context, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(30)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(ours ? Icons.verified : Icons.remove_circle_outline,
                        size: 20,
                        color: ours ? AppColors.green : AppColors.muted),
                    const SizedBox(width: 8),
                    Text('Processed by SellOrganise: ${ours ? 'Yes' : 'No'}',
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ),
            ]),
      );
}

/// The steps of an order: name, whether done, and when if that was recorded.
List<(String, bool, String)> orderSteps(
    Map<String, dynamic> o, Map<String, dynamic>? label) {
  final status = s(o['status']);
  if (status == 'Cancelled') {
    return [
      ('Order received', true, stepTime(o['createdAt'])),
      ('Cancelled', true, stepTime(o['tCancelled'])),
    ];
  }
  final gone = ['Shipped', 'Delivered', 'RTO', 'Customer return']
      .contains(status);
  final packed = gone || status == 'Ready to ship';
  final steps = [
    ('Order received', true, stepTime(o['createdAt'])),
    ('Picked', packed || o['picked'] == true, stepTime(o['tPicked'])),
    ('Packed', packed, stepTime(o['tPacked'])),
    ('Manifest', gone || s(o['manifest']).isNotEmpty, stepTime(o['tManifest'])),
    ('Dispatched', gone, stepTime(o['tDispatched'])),
    ('Delivered', status == 'Delivered', stepTime(o['tDelivered'])),
    if (status == 'RTO' || status == 'Customer return')
      (status, true, s(o['received'])),
  ];
  // A time kept from an earlier update is not shown on a step not yet done.
  return [for (final (name, done, at) in steps) (name, done, done ? at : '')];
}

class _OrderDetailPageState extends State<OrderDetailPage> {
  List<Map<String, dynamic>>? _orders;
  Map<String, dynamic>? _label;
  Map<String, Msku> _masters = const {};
  Map<String, String> _links = const {};

  /// What the marketplace says right now (Flipkart only).
  Map<String, dynamic> _live = const {};
  String _asked = '';
  String? _error;
  final _subs = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final x in _subs) {
      x.cancel();
    }
    super.dispose();
  }

  /// Follows the order and its label, so the page changes as they do.
  Future<void> _load() async {
    try {
      final key = labelKey(widget.id);
      var id = widget.id;
      final first = await col('labels')
          .where('keys', arrayContains: key)
          .limit(1)
          .get();
      if (first.docs.isNotEmpty) id = s(first.docs.first.data()['orderId']);
      if ((await col('orders').where('orderId', isEqualTo: id).limit(1).get())
          .docs
          .isEmpty) {
        id = widget.id.toUpperCase();
      }
      final m = await col('masterSkus').get();
      final l = await col('listingMap').get();
      if (!mounted) return;
      _masters = {for (final d in m.docs) d.id: Msku.fromMap(d.id, d.data())};
      _links = {
        for (final d in l.docs)
          if (s(d.data()['master']).isNotEmpty)
            '${s(d.data()['account'])}|${s(d.data()['sku'])}'.toLowerCase():
                s(d.data()['master'])
      };
      void fail(Object e) {
        if (mounted) setState(() => _error = '$e');
      }

      _subs.add(col('labels')
          .where('keys', arrayContains: key)
          .limit(1)
          .snapshots()
          .listen((q) {
        if (mounted) {
          setState(() =>
              _label = q.docs.isEmpty ? null : q.docs.first.data());
        }
      }, onError: fail));
      _subs.add(col('orders')
          .where('orderId', isEqualTo: id)
          .snapshots()
          .listen((q) {
        if (!mounted) return;
        setState(() => _orders = [
              for (final d in q.docs)
                if (!isGhost(d.data())) d.data()
            ]);
        _askLive();
      }, onError: fail));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Asks Flipkart again whenever the status changes.
  Future<void> _askLive() async {
    final o = (_orders ?? const []).isEmpty ? null : _orders!.first;
    if (o == null || s(o['shipmentId']).isEmpty) return;
    final now = '${o['shipmentId']}|${o['status']}';
    if (now == _asked) return;
    _asked = now;
    final r = await mailService({
      'action': 'api_fk_detail',
      'account': s(o['account']),
      'shipmentIds': [s(o['shipmentId'])],
    });
    if (!mounted) return;
    setState(() => _live = r['ok'] == true ? r : {'failed': true});
    if (r['ok'] != true) return;
    // Kept on the order, so next time it is there at once.
    final keep = <String, String>{
      for (final (from, to) in [
        ('name', 'customer'),
        ('place', 'place'),
        ('courier', 'courier'),
        ('tracking', 'tracking'),
        ('pickupTracking', 'pickupTracking')
      ])
        if (s(r[from]).isNotEmpty && s(r[from]) != s(o[to])) to: s(r[from])
    };
    if (keep.isEmpty) return;
    try {
      final got = await col('orders')
          .where('shipmentId', isEqualTo: s(o['shipmentId']))
          .get();
      for (final d in got.docs) {
        await d.reference.update(keep);
      }
    } catch (e) {
      debugPrint('Keep details: $e');
    }
  }

  /// A detail from Flipkart: the live one, else the saved one.
  String _detail(Object? live, Object? saved) {
    if (s(live).isNotEmpty) return s(live);
    return s(saved);
  }

  /// Says so while Flipkart is still being asked for a missing detail.
  String _wait(Map<String, dynamic> o, String value) => value.isEmpty &&
          _live.isEmpty &&
          s(o['shipmentId']).isNotEmpty
      ? 'Loading…'
      : value;

  Msku? _masterOf(Map<String, dynamic> o) {
    final sku = s(o['sku']).trim();
    final linked = _links['${s(o['account'])}|$sku'.toLowerCase()];
    return _masters[
        (linked ?? '').isNotEmpty ? linked : findCode(sku, _masters.keys)];
  }

  Future<void> _download(Object? packed, String kind, String id) async {
    try {
      if (kind == 'label') {
        final ok = await guardReprint(context, [
          {'orderId': id}
        ]);
        if (ok == null || ok.isEmpty || !mounted) return;
      }
      final bytes = unpackLabel((packed as Blob).bytes);
      await savePdf(context,
          '$kind-${id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf', bytes);
      if (kind == 'label') await markLabelled([id]);
    } catch (e) {
      if (mounted) toast(context, 'Could not save the file: $e');
    }
  }

  Widget _facts(List<(String, String)> rows) => Column(children: [
        for (final (name, value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  width: 130,
                  child: Text(name,
                      style: const TextStyle(
                          fontSize: 13, color: AppColors.muted))),
              Expanded(
                  child: SelectableText(value.isEmpty ? 'NA' : value,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600))),
            ]),
          ),
      ]);

  Widget _info(Map<String, dynamic> o, List<Map<String, dynamic>> lines) {
    final label = _label ?? const <String, dynamic>{};
    final status = s(o['status']);
    final stage = stageOf(o);
    final amount = lines.fold<num>(0, (a, x) => a + n(x['amount']));
    final left = _facts([
      ('Channel', s(o['account'] ?? label['platform'])),
      ('Order number', s(o['orderId'] ?? label['orderId'])),
      ('Shipment ID', s(o['shipmentId'])),
      ('Item ID', s(o['itemId'])),
      ('Order date', s(o['date'] ?? label['orderDate'])),
      ('Notes', s(o['notes'])),
    ]);
    final right = _facts([
      ('Dispatch by', s(o['shipByAt'] ?? o['shipBy'])),
      ('Order amount', amount > 0 ? rs(amount) : ''),
      ('Payment mode', s(o['payment'])),
      ('Customer name', _wait(o, _detail(_live['name'], o['customer']))),
      (
        'Delivery address',
        _wait(
            o,
            _detail(
                _live['place'],
                s(o['place']).isNotEmpty
                    ? o['place']
                    : [s(o['city']), s(o['state']), s(o['pincode'])]
                        .where((x) => x.isNotEmpty)
                        .join(', ')))
      ),
      ('Batch ID', s(o['batch']).isEmpty ? 'Not in a batch' : s(o['batch'])),
      ('Picklist ID',
          s(o['picklist']).isEmpty ? 'Not made yet' : s(o['picklist'])),
      ('Manifest ID',
          s(o['manifest']).isEmpty ? 'Not made yet' : s(o['manifest'])),
      (
        'Pack verification',
        o['verified'] == true
            ? 'Correct item packed ${stepTime(o['verifiedAt'])}'.trim()
            : 'Not verified'
      ),
      // Only returned orders have these.
      if (s(o['retType']).isNotEmpty || s(o['received']).isNotEmpty) ...[
        ('Return type', s(o['retType'])),
        ('Return tracking', s(o['retTracking'])),
        ('Return received', s(o['received'])),
        ('Putaway', s(o['putaway'])),
        ('Claim', s(o['claim'])),
      ],
    ]);
    return AppCard(
      title: 'Order no: ${s(o['orderId'] ?? label['orderId'])}',
      child: LayoutBuilder(
        builder: (context, box) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(spacing: 6, children: [
                if (status.isNotEmpty) Pill(status, orderStatusColor(status)),
                if (stage != null && stage != status)
                  Pill(stage, AppColors.blue),
              ]),
              const SizedBox(height: 10),
              if (box.maxWidth < 620) ...[left, right] else
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: left),
                  const SizedBox(width: 28),
                  Expanded(child: right),
                ]),
            ]),
      ),
    );
  }

  Widget _shipping(List<Map<String, dynamic>> lines, String id) {
    final o = lines.isEmpty ? const <String, dynamic>{} : lines.first;
    final l = _label;
    String pick(Object? a, Object? b) => s(a).isNotEmpty ? s(a) : s(b);
    Future<void> get(String field, DocKind kind) => l?[field] != null
        ? _download(l![field], field == 'data' ? 'label' : 'invoice', id)
        : downloadOrderDocs(context, lines.isEmpty ? [{'orderId': id}] : lines,
            kind);
    return AppCard(
      title: 'Shipping details',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _facts([
          ('Courier partner', pick(_live['courier'], l?['courier'] ?? o['courier'])),
          ('Forward tracking ID', pick(_live['tracking'], l?['awb'] ?? o['tracking'])),
          ('Pickup tracking ID',
              _detail(_live['pickupTracking'], o['pickupTracking'])),
          (
            'Dispatched on',
            orderSteps(o, l).any((x) => x.$1 == 'Dispatched' && x.$2)
                ? stepTime(o['tDispatched'])
                : ''
          ),
        ]),
        const Divider(height: 22),
        Wrap(spacing: 10, runSpacing: 8, children: [
          FilledButton.icon(
              onPressed: () => get('data', DocKind.label),
              icon: const Icon(Icons.download, size: 18),
              label: const Text('Label')),
          OutlinedButton.icon(
              onPressed: () => get('invoice', DocKind.invoice),
              icon: const Icon(Icons.description_outlined, size: 18),
              label: const Text('Invoice')),
          if (s(o['account']).startsWith('Flipkart') &&
              const {'Pending', 'Ready to ship'}.contains(s(o['status'])))
            TextButton(
                onPressed: () =>
                    cancelOnFlipkart(context, s(o['account']), id),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: const Text('Cancel on Flipkart')),
        ]),
        if (l != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
                'Saved label: ${labelDaysLeft(n(l['at']).toInt(), DateTime.now(), s(l['platform']))} days left',
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
      ]),
    );
  }

  Widget _items(List<Map<String, dynamic>> lines) => AppCard(
        title: 'Order items',
        child: Column(children: [
          for (final (i, o) in lines.indexed) ...[
            if (i > 0) const Divider(height: 18),
            Builder(builder: (context) {
              final m = _masterOf(o);
              return Row(children: [
                SizedBox(width: 26, child: Text('${i + 1}')),
                ListingPhoto(s(o['account']), s(o['sku']), size: 56),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(m?.code ?? 'Not linked to a master SKU',
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: m == null ? AppColors.red : null)),
                        Text(
                            m != null && m.name.isNotEmpty
                                ? m.name
                                : s(o['title']),
                            style: const TextStyle(fontSize: 13)),
                        Text('Channel SKU: ${s(o['sku'])}',
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.muted)),
                      ]),
                ),
                Text('Qty ${n(o['qty']).toStringAsFixed(0)}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ]);
            }),
          ],
        ]),
      );

  Widget _dot(bool done) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? AppColors.mint : AppColors.border),
        child: Icon(done ? Icons.check : Icons.circle,
            size: done ? 17 : 8,
            color: done ? AppColors.primary : AppColors.muted),
      );

  Widget _timeline(List<(String, bool, String)> steps) => AppCard(
        title: 'Order timeline',
        child: LayoutBuilder(builder: (context, box) {
          final width = box.maxWidth / steps.length < 110
              ? 110.0
              : box.maxWidth / steps.length;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (i, step) in steps.indexed)
                SizedBox(
                  width: width,
                  child: Column(children: [
                    Row(children: [
                      Expanded(
                          child: Container(
                              height: 2,
                              color: i == 0
                                  ? Colors.transparent
                                  : step.$2
                                      ? AppColors.primary
                                      : AppColors.border)),
                      _dot(step.$2),
                      Expanded(
                          child: Container(
                              height: 2,
                              color: i == steps.length - 1
                                  ? Colors.transparent
                                  : steps[i + 1].$2
                                      ? AppColors.primary
                                      : AppColors.border)),
                    ]),
                    const SizedBox(height: 6),
                    Text(step.$1,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: step.$2 ? null : AppColors.muted)),
                    Text(step.$3,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.muted)),
                  ]),
                ),
            ]),
          );
        }),
      );

  Widget _history(Map<String, dynamic> o) {
    final at = _label?['at'];
    final events = [
      for (final (name, done, time) in orderSteps(o, _label))
        if (done && time.isNotEmpty) (name, time),
      if (stepTime(at).isNotEmpty) ('Label saved', stepTime(at)),
      if (stepTime(o['tPicklist']).isNotEmpty)
        ('Added to picklist', stepTime(o['tPicklist'])),
    ];
    // Oldest first, whatever kind of step it is.
    events.sort((a, b) => stepOrder(a.$2).compareTo(stepOrder(b.$2)));
    return AppCard(
      title: 'Order history',
      child: events.isEmpty
          ? const Text('No times were recorded for this older order.',
              style: TextStyle(color: AppColors.muted))
          : Column(children: [
              for (final (name, time) in events)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.notifications_none,
                      color: AppColors.primary),
                  title: Text(name,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(time),
                ),
            ]),
    );
  }

  Widget _page() {
    final lines = _orders!;
    final label = _label;
    if (lines.isEmpty && label == null) {
      return const EmptyState('No order or label with this ID.',
          icon: Icons.search_off);
    }
    final o = lines.isEmpty ? const <String, dynamic>{} : lines.first;
    final id = s(label?['orderId'] ?? o['orderId'] ?? widget.id);
    const gap = SizedBox(height: 14);
    final main = [
      _Banner(s(o['account'] ?? label?['platform']), id,
          doneBySellOrganise(lines)),
      gap,
      _Rise(0, _info(o, lines)),
      if (lines.isNotEmpty) ...[
        gap,
        _Rise(1, _items(lines)),
        gap,
        _Rise(2, _timeline(orderSteps(o, label))),
      ],
    ];
    final side = [
      _Rise(1, _shipping(lines, id)),
      if (lines.isNotEmpty) ...[gap, _Rise(2, _history(o))],
    ];
    return LayoutBuilder(
      builder: (context, box) => ListView(
        padding: const EdgeInsets.all(16),
        children: box.maxWidth < 980
            ? [...main, gap, ...side]
            : [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 2, child: Column(children: main)),
                  const SizedBox(width: 14),
                  Expanded(child: Column(children: side)),
                ]),
              ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Order details')),
        body: _error != null
            ? Center(child: Text('Could not load: $_error'))
            : _orders == null
                ? const Center(child: CircularProgressIndicator())
                : _page(),
      );
}
