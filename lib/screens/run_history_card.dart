import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../label_docs.dart';
import '../widgets.dart';
import 'order_table.dart';

/// The last runs of the auto processor, each with its downloads.
class RunHistoryCard extends StatelessWidget {
  const RunHistoryCard({super.key});

  Future<void> _get(BuildContext context, Map run, String what) async {
    final ids = [for (final o in run['orders'] as List) '$o'];
    final orders = <Map<String, dynamic>>[];
    for (var i = 0; i < ids.length; i += 30) {
      final got = await col('orders')
          .where('orderId', whereIn: ids.skip(i).take(30).toList())
          .get();
      orders.addAll([for (final d in got.docs) d.data()]);
    }
    if (!context.mounted) return;
    if (what == 'zip') {
      await downloadOrderZip(context, orders);
    } else {
      await downloadOrderDocs(
          context,
          orders,
          switch (what) {
            'label' => DocKind.label,
            'invoice' => DocKind.invoice,
            _ => DocKind.both,
          });
    }
  }

  /// 'Channel: 3 single, 1 multi' for each channel of a run.
  String _channels(Map run) {
    final lines = (run['lines'] as List?) ?? const [];
    final pieces = <String, num>{}, account = <String, String>{};
    for (final l in lines.cast<Map>()) {
      final id = s(l['o']);
      pieces[id] = (pieces[id] ?? 0) + n(l['q']);
      account[id] = s(l['a']);
    }
    return [
      for (final a in account.values.toSet())
        '$a: ${pieces.keys.where((k) => account[k] == a && pieces[k]! <= 1).length} single, '
            '${pieces.keys.where((k) => account[k] == a && pieces[k]! > 1).length} multi'
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) => AppCard(
        title: 'Processing history',
        subtitle: 'The last 20 runs.',
        child: StreamBuilder(
          stream: col('settings').doc('autoRuns').snapshots(),
          builder: (context, snap) {
            final list = (snap.data?.data()?['list'] as List?) ?? const [];
            if (list.isEmpty) return const Text('No run yet.');
            return Column(children: [
              for (final r in list.cast<Map>())
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${r['id']}  ·  ${whenText(n(r['at']))}'),
                  subtitle: Text([
                    '${(r['orders'] as List).length} processed, ${r['held']} held',
                    _channels(r),
                    for (final f
                        in ((r['fails'] as List?) ?? const []).take(5))
                      '${(f as Map)['o']}: ${f['why']}',
                  ].where((t) => t.isNotEmpty).join('\n')),
                  trailing: PopupMenuButton<String>(
                    icon: const Icon(Icons.download),
                    onSelected: (v) => v == 'sheet'
                        ? giveSheet(context, '${r['id']}.xlsx', [
                            ['Order ID'],
                            for (final o in r['orders'] as List) ['$o'],
                          ])
                        : _get(context, r, v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'label', child: Text('Labels')),
                      PopupMenuItem(value: 'invoice', child: Text('Invoices')),
                      PopupMenuItem(value: 'both', child: Text('Combined')),
                      PopupMenuItem(value: 'sheet', child: Text('Orders sheet')),
                      PopupMenuItem(value: 'zip', child: Text('ZIP')),
                    ],
                  ),
                ),
            ]);
          },
        ),
      );
}
