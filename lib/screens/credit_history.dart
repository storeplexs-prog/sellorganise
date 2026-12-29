import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import 'ims/common.dart' show mutedSmall;

/// Which order used a credit: one row for each order since the plan began.
class CreditHistoryPage extends StatefulWidget {
  const CreditHistoryPage({super.key, required this.from, required this.rate});
  final String from;
  final num rate;

  @override
  State<CreditHistoryPage> createState() => _CreditHistoryPageState();
}

class _CreditHistoryPageState extends State<CreditHistoryPage> {
  int _limit = 100;
  String _find = '';

  Query<Map<String, dynamic>> get _query => _find.isEmpty
      ? col('orders')
          .where('date', isGreaterThanOrEqualTo: widget.from)
          .orderBy('date', descending: true)
          .limit(_limit)
      : col('orders').where('orderId', isEqualTo: _find);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Credit history')),
        body: SelectionArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                decoration: const InputDecoration(
                    labelText: 'Find by order ID, then press Enter',
                    prefixIcon: Icon(Icons.search)),
                onSubmitted: (v) => setState(() => _find = v.trim()),
              ),
            ),
            Expanded(
              child: StreamBuilder(
                stream: _query.snapshots(),
                builder: (context, snap) {
                  if (snap.hasError) {
                    return const Center(child: Text('Could not load'));
                  }
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  // The items of one order are one row: one credit.
                  final byOrder = <String, List<Map<String, dynamic>>>{};
                  for (final d in snap.data!.docs) {
                    final o = d.data();
                    if (isGhost(o)) continue;
                    if (s(o['date']).compareTo(widget.from) < 0) continue;
                    byOrder.putIfAbsent(s(o['orderId']), () => []).add(o);
                  }
                  final docs = byOrder.values.toList();
                  if (docs.isEmpty) {
                    return const Center(
                        child: Text('No credit used for this'));
                  }
                  final more =
                      _find.isEmpty && snap.data!.docs.length >= _limit;
                  return ListView.separated(
                    itemCount: docs.length + (more ? 1 : 0),
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      if (i == docs.length) {
                        return TextButton(
                            onPressed: () => setState(() => _limit += 100),
                            child: const Text('Show more'));
                      }
                      final o = docs[i].first;
                      final skus = docs[i]
                          .map((d) => s(d['sku']))
                          .where((v) => v.isNotEmpty)
                          .join(', ');
                      return ListTile(
                        dense: true,
                        title: Text(s(o['orderId']),
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                            [o['date'], o['account'], skus]
                                .map(s)
                                .where((v) => v.isNotEmpty)
                                .join('  |  '),
                            style: mutedSmall),
                        trailing: Text('₹${widget.rate}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                      );
                    },
                  );
                },
              ),
            ),
          ]),
        ),
      );
}
