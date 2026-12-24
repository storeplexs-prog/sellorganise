import 'package:flutter/material.dart';

import '../bulk.dart';
import '../data.dart';
import '../trash.dart';
import '../widgets.dart';

const _kinds = {
  'orders': 'Order',
  'tasks': 'Task',
  'pnl': 'Sales entry',
  'masterSkus': 'Master SKU',
  'listingMap': 'Channel SKU',
  'categories': 'Category',
  'accounts': 'Account',
  'products': 'Product',
  'shelves': 'Shelf',
  'stockMoves': 'Stock log',
  'kitJobs': 'Kit job',
  'imsUploads': 'Upload history',
};

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Recycle bin')),
        body: QueryList(
          query: col('trash').orderBy('at', descending: true).limit(500),
          builder: (context, docs) => docs.isEmpty
              ? const Center(child: Text('Nothing deleted.'))
              : Column(children: [
                  const SizedBox(height: 10),
                  BulkBar<Doc>(
                    rows: docs,
                    keyOf: (d) => d.id,
                    picked: _picked,
                    onChanged: () => setState(() {}),
                    actions: [
                      BulkAction('Restore', Icons.restore, (r) async {
                        for (final d in r) {
                          await restore(d);
                        }
                        return true;
                      }),
                    ],
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: docs.length,
                      itemBuilder: (context, i) {
                        final d = docs[i];
                        final t = d.data();
                        return Pickable(
                          key: ValueKey(d.id),
                          id: d.id,
                          picked: _picked,
                          onChanged: () => setState(() {}),
                          child: Card(
                            margin: const EdgeInsets.fromLTRB(4, 4, 16, 4),
                            child: ListTile(
                              title: Text(s(t['label'])),
                              subtitle: Text(
                                  '${_kinds[s(t['kind'])] ?? s(t['kind'])} · deleted by ${s(t['by'])}'),
                              trailing: TextButton(
                                  onPressed: () async {
                                    try {
                                      await restore(d);
                                    } catch (e) {
                                      if (context.mounted) {
                                        toast(context, 'Not restored: $e');
                                      }
                                    }
                                  },
                                  child: const Text('Restore')),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ]),
        ),
      );
}
