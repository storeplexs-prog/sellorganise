import 'package:flutter/material.dart';

import '../bulk.dart';
import '../data.dart';
import '../ims/files.dart';
import '../ui.dart';
import '../widgets.dart';
import 'pick_settings.dart';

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
        : s(o['status']) == 'Pending' && o['picked'] != true);

class BatchPage extends StatelessWidget {
  const BatchPage({super.key, required this.manifests});
  final bool manifests;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Column(children: [
          Row(children: [
            const Expanded(
              child: TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [Tab(text: 'Open'), Tab(text: 'Closed')]),
            ),
            if (!manifests)
              TextButton.icon(
                  onPressed: () => editPickSettings(context),
                  icon: const Icon(Icons.tune, size: 18),
                  label: const Text('Pick list columns')),
          ]),
          Expanded(
            child: QueryList(
              query: col('orders').orderBy('date', descending: true).limit(2000),
              builder: (context, docs) {
                final groups =
                    groupBatches<Doc>(docs, (d) => d.data(), manifests);
                Widget list(bool open) {
                  final ids = [
                    for (final e in groups.entries)
                      if (batchOpen(e.value.map((d) => d.data()), manifests) ==
                          open)
                        e.key
                  ]..sort((a, b) => b.compareTo(a));
                  if (ids.isEmpty) {
                    return Center(
                        child: Text(manifests
                            ? 'No manifests. Add orders from Shipments › Ready to ship.'
                            : 'No picklists. Select orders in Shipments › New.'));
                  }
                  return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        for (final (i, id) in ids.indexed)
                          Appear(
                              order: i,
                              child: _card(context, id, groups[id]!, open)),
                      ]);
                }

                return TabBarView(children: [list(true), list(false)]);
              },
            ),
          ),
        ]),
      );

  Widget _card(BuildContext context, String id, List<Doc> docs, bool open) {
    final orders = [for (final d in docs) d.data()];
    final count = orderCount(orders);
    final pieces =
        oncePerLine(orders).fold<num>(0, (a, o) => a + n(o['qty']));
    return Card(
      child: ListTile(
        title: Text(id, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(
            '$count order${count == 1 ? '' : 's'} · ${pieces.toStringAsFixed(0)} pieces'),
        trailing: Wrap(spacing: 4, children: [
          IconButton(
            tooltip: 'Download sheet',
            icon: const Icon(Icons.download),
            onPressed: () => manifests
                ? giveSheet(context, 'manifest-${today()}.xlsx', [
                    ['#', 'Order ID', 'SKU', 'Qty', 'Courier signature'],
                    for (final (i, o) in orders.indexed)
                      [i + 1, o['orderId'], o['sku'], o['qty'], ''],
                  ])
                : givePickList(context, orders),
          ),
          if (open)
            FilledButton(
              onPressed: () async {
                if (!await confirm(
                    context,
                    manifests
                        ? 'Mark all orders in this manifest dispatched?'
                        : 'Mark all orders in this picklist picked?')) {
                  return;
                }
                await writeMany([
                  for (final d in docs)
                    if (s(d.data()['status']) ==
                        (manifests ? 'Ready to ship' : 'Pending'))
                      d.reference
                ], manifests ? {'status': 'Shipped'} : {'picked': true});
              },
              child: Text(manifests ? 'Dispatch' : 'Picked'),
            ),
        ]),
      ),
    );
  }
}
