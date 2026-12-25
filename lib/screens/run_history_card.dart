import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../ui.dart';
import '../widgets.dart';

/// The last runs of the auto processor, each with its order list.
class RunHistoryCard extends StatelessWidget {
  const RunHistoryCard({super.key});

  @override
  Widget build(BuildContext context) => AppCard(
        title: 'Processing history',
        subtitle: 'The last 30 runs.',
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
                  title: Text('${r['id']}'),
                  subtitle: Text(
                      '${(r['orders'] as List).length} processed, ${r['held']} held'),
                  trailing: IconButton(
                    tooltip: 'Orders sheet',
                    icon: const Icon(Icons.download),
                    onPressed: () => giveSheet(context, '${r['id']}.xlsx', [
                      ['Order ID'],
                      for (final o in r['orders'] as List) ['$o'],
                    ]),
                  ),
                ),
            ]);
          },
        ),
      );
}
