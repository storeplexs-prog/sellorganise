import 'package:flutter/material.dart';

import '../data.dart';
import '../label_docs.dart';
import 'order_table.dart';
import 'so_table.dart';

/// Orders packed together through the marketplace API, one row per batch.
class BatchProcessingPage extends StatefulWidget {
  const BatchProcessingPage({super.key});

  @override
  State<BatchProcessingPage> createState() => _BatchProcessingPageState();
}

class _BatchProcessingPageState extends State<BatchProcessingPage> {
  final _picked = <String>{};
  final _filters = <String, String>{};

  String _channel(List<Map<String, dynamic>> l) =>
      {for (final o in l) s(o['account'])}.join(', ');
  int _count(Iterable<Map<String, dynamic>> l) =>
      {for (final o in l) s(o['orderId'])}.length;

  @override
  Widget build(BuildContext context) {
    final from =
        DateTime.now().subtract(const Duration(days: 7)).millisecondsSinceEpoch;
    return StreamBuilder(
      stream: col('orders')
          .where('batchAt', isGreaterThanOrEqualTo: from)
          .snapshots(),
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('${snap.error}'));
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final groups = <String, List<Map<String, dynamic>>>{};
        for (final d in snap.data!.docs) {
          if (isGhost(d.data())) continue;
          (groups[s(d.data()['batch'])] ??= []).add(d.data());
        }
        final rows = groups.entries.toList()
          ..sort((a, b) => b.key.compareTo(a.key));
        Widget button(String text, List<Map<String, dynamic>> l, DocKind k) =>
            TextButton(
                onPressed: () => downloadOrderDocs(context, l, k),
                child: Text(text));
        return ListView(children: [
          const PageHead('Batch Processing (last 7 days)'),
          if (rows.isEmpty)
            const Padding(
                padding: EdgeInsets.all(20),
                child: Text('No batch yet. Pack Flipkart orders from '
                    'Shipments and the batch appears here.')),
          if (rows.isNotEmpty)
            SizedBox(
              height: 520,
              child: SoTable<MapEntry<String, List<Map<String, dynamic>>>>(
                rows: rows,
                keyOf: (r) => r.key,
                picked: _picked,
                onChanged: () => setState(() {}),
                filterOptions: const {},
                filters: _filters,
                csvName: 'batches',
                columns: [
                  SoColumn('Batch ID', 150,
                      (r) => cellText(r.key, bold: true),
                      text: (r) => r.key),
                  SoColumn(
                      'Processed Time',
                      140,
                      (r) => cellText(whenText(timeOf(r.value, 'batchAt'))),
                      text: (r) => whenText(timeOf(r.value, 'batchAt'))),
                  SoColumn('Channel', 170, (r) => cellText(_channel(r.value)),
                      text: (r) => _channel(r.value)),
                  SoColumn('Batch Size', 90,
                      (r) => cellText('${_count(r.value)}'),
                      text: (r) => '${_count(r.value)}'),
                  SoColumn(
                      'Cancelled',
                      90,
                      (r) => cellText(
                          '${_count(r.value.where((o) => s(o['status']) == 'Cancelled'))}')),
                  SoColumn('Labels', 110,
                      (r) => button('Labels', r.value, DocKind.label)),
                  SoColumn('Invoices', 110,
                      (r) => button('Invoices', r.value, DocKind.invoice)),
                  SoColumn(
                      'Zip',
                      90,
                      (r) => TextButton(
                          onPressed: () => downloadOrderZip(context, r.value),
                          child: const Text('ZIP'))),
                ],
              ),
            ),
        ]);
      },
    );
  }
}
