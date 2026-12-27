import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../label_docs.dart';
import '../label_store.dart';
import '../labels/save.dart';
import '../ui.dart';
import '../widgets.dart';

/// Everything about one order: its details, label and invoice.
/// [id] is an order ID or a tracking ID.
class OrderDetailPage extends StatefulWidget {
  const OrderDetailPage(this.id, {super.key});
  final String id;

  @override
  State<OrderDetailPage> createState() => _OrderDetailPageState();
}

/// The rows of the details card; empty values are left out.
List<(String, String)> orderFacts(
    Map<String, dynamic>? order, Map<String, dynamic>? label) {
  final o = order ?? const <String, dynamic>{};
  final l = label ?? const <String, dynamic>{};
  String pick(Object? a, Object? b) => s(a).isNotEmpty ? s(a) : s(b);
  final qty = n(o['qty'] ?? l['qty']);
  return [
    ('Order ID', pick(o['orderId'], l['orderId'])),
    ('Tracking ID', s(l['awb'])),
    ('Courier', s(l['courier'])),
    ('Account', pick(o['account'], l['platform'])),
    ('Order date', pick(o['date'], l['orderDate'])),
    ('SKU', pick(o['sku'], l['sku'])),
    ('Master SKU', s(l['msku'])),
    ('Quantity', qty > 0 ? qty.toStringAsFixed(0) : ''),
    ('Amount', o['amount'] == null ? '' : rs(n(o['amount']))),
    ('Status', s(o['status'])),
    ('Picklist', s(o['picklist'])),
    ('Manifest', s(o['manifest'])),
    ('Return received', s(o['received'])),
    ('Claim', s(o['claim'])),
    ('Put away', s(o['putaway'])),
    ('Notes', s(o['notes'])),
  ].where((r) => r.$2.isNotEmpty).toList();
}

class _OrderDetailPageState extends State<OrderDetailPage> {
  late final Future<(List<Map<String, dynamic>>, Map<String, dynamic>?)> _data =
      _load();

  Future<(List<Map<String, dynamic>>, Map<String, dynamic>?)> _load() async {
    final labels = await col('labels')
        .where('keys', arrayContains: labelKey(widget.id))
        .limit(1)
        .get();
    final label = labels.docs.isEmpty ? null : labels.docs.first.data();
    var orders =
        await col('orders').where('orderId', isEqualTo: widget.id).get();
    if (orders.docs.isEmpty) {
      orders = await col('orders')
          .where('orderId', isEqualTo: widget.id.toUpperCase())
          .get();
    }
    if (orders.docs.isEmpty && label != null) {
      orders = await col('orders')
          .where('orderId', isEqualTo: s(label['orderId']))
          .get();
    }
    return ([for (final d in orders.docs) d.data()], label);
  }

  Future<void> _download(Object? packed, String kind, String id) async {
    try {
      final bytes = unpackLabel((packed as Blob).bytes);
      final name = '$kind-${id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf';
      if (kIsWeb) {
        await XFile.fromData(bytes, name: name, mimeType: 'application/pdf')
            .saveTo(name);
        if (mounted) toast(context, 'Downloaded $name');
      } else {
        final path = await saveLabelFile(name, bytes);
        if (mounted) toast(context, 'Saved: $path');
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not save the file: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Order details')),
        body: FutureBuilder(
          future: _data,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(child: Text('Could not load: ${snap.error}'));
            }
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final (orders, label) = snap.data!;
            if (orders.isEmpty && label == null) {
              return const EmptyState('No order or label with this ID.',
                  icon: Icons.search_off);
            }
            final id = s(label?['orderId'] ??
                (orders.isEmpty ? widget.id : orders.first['orderId']));
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  AppCard(
                    title: 'Documents',
                    subtitle: label == null
                        ? 'Sort this order\'s label once and both are kept here.'
                        : '${labelDaysLeft(n(label['at']).toInt(), DateTime.now())} days left',
                    child: Wrap(spacing: 12, runSpacing: 8, children: [
                      FilledButton.icon(
                          onPressed: label?['data'] != null
                              ? () => _download(label!['data'], 'label', id)
                              : orders.isEmpty
                                  ? null
                                  : () => downloadOrderDocs(
                                      context, orders, DocKind.label),
                          icon: const Icon(Icons.download, size: 18),
                          label: const Text('Label')),
                      OutlinedButton.icon(
                          onPressed: label?['invoice'] == null
                              ? null
                              : () =>
                                  _download(label!['invoice'], 'invoice', id),
                          icon: const Icon(Icons.description_outlined, size: 18),
                          label: const Text('Invoice')),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  // One card per line of the order.
                  for (final o in orders.isEmpty ? [null] : orders) ...[
                    AppCard(
                      title: 'Details',
                      child: Column(children: [
                        for (final (name, value) in orderFacts(o, label))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                      width: 140,
                                      child: Text(name,
                                          style: const TextStyle(
                                              color: AppColors.muted))),
                                  Expanded(
                                      child: SelectableText(value,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w600))),
                                ]),
                          ),
                      ]),
                    ),
                    const SizedBox(height: 12),
                  ],
                ]),
              ),
            );
          },
        ),
      );
}
