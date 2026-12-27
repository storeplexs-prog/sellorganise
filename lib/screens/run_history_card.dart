import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../label_docs.dart';
import '../ui.dart';
import 'order_table.dart';

/// The runs of the auto processor, by day and channel, with downloads.
class RunHistoryCard extends StatefulWidget {
  const RunHistoryCard({super.key});

  @override
  State<RunHistoryCard> createState() => _RunHistoryCardState();
}

class _RunHistoryCardState extends State<RunHistoryCard> {
  /// Days back from today; -1 is every kept run.
  int _back = -1;
  String _channel = '';
  final _picked = <String>{};

  Future<void> _get(String name, List<String> ids, String what) async {
    if (what == 'sheet') {
      await giveSheet(context, '$name.xlsx', [
        ['Order ID'],
        for (final o in ids) [o],
      ]);
      return;
    }
    final orders = <Map<String, dynamic>>[];
    for (var i = 0; i < ids.length; i += 30) {
      final got = await col('orders')
          .where('orderId', whereIn: ids.skip(i).take(30).toList())
          .get();
      orders.addAll([for (final d in got.docs) d.data()]);
    }
    if (!mounted) return;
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

  Widget _menu(String text, IconData icon, String name, List<String> ids) =>
      PopupMenuButton<String>(
        enabled: ids.isNotEmpty,
        onSelected: (v) => _get(name, ids, v),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'label', child: Text('Labels')),
          PopupMenuItem(value: 'invoice', child: Text('Invoices')),
          PopupMenuItem(value: 'both', child: Text('Combined')),
          PopupMenuItem(value: 'sheet', child: Text('Orders sheet')),
          PopupMenuItem(value: 'zip', child: Text('ZIP')),
        ],
        child: Chip(avatar: Icon(icon, size: 16), label: Text(text)),
      );

  /// One line for each channel: its single and multi quantity orders.
  List<Widget> _channels(Map run) {
    final pieces = <String, num>{}, account = <String, String>{};
    for (final l in ((run['lines'] as List?) ?? const []).cast<Map>()) {
      final id = s(l['o']);
      pieces[id] = (pieces[id] ?? 0) + n(l['q']);
      account[id] = s(l['a']);
    }
    return [
      for (final a in account.values.toSet())
        if (_channel.isEmpty || a == _channel)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(a, style: const TextStyle(fontWeight: FontWeight.w700)),
                  for (final (label, multi) in [
                    ('Single qty', false),
                    ('Multi qty', true)
                  ])
                    () {
                      final ids = [
                        for (final k in pieces.keys)
                          if (account[k] == a && (pieces[k]! > 1) == multi) k
                      ];
                      return _menu('$label: ${ids.length}', Icons.download,
                          '${run['id']}', ids);
                    }(),
                ]),
          )
    ];
  }

  @override
  Widget build(BuildContext context) => AppCard(
        title: 'Auto processed orders history',
        subtitle: 'The last 30 runs.',
        child: StreamBuilder(
          stream: col('settings').doc('autoRuns').snapshots(),
          builder: (context, snap) {
            final all = ((snap.data?.data()?['list'] as List?) ?? const [])
                .cast<Map>();
            final channels = {
              for (final r in all)
                for (final l in ((r['lines'] as List?) ?? const []).cast<Map>())
                  s(l['a'])
            }.toList()
              ..sort();
            final day = _back < 0
                ? ''
                : ymd(DateTime.now().subtract(Duration(days: _back)));
            final list = [
              for (final r in all)
                if ((day.isEmpty ||
                        ymd(DateTime.fromMillisecondsSinceEpoch(
                                n(r['at']).toInt())) ==
                            day) &&
                    (_channel.isEmpty ||
                        ((r['lines'] as List?) ?? const [])
                            .any((l) => s((l as Map)['a']) == _channel)))
                  r
            ];
            final selected = [
              for (final r in list)
                if (_picked.contains(r['id']))
                  for (final o in r['orders'] as List) '$o'
            ];
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        DropdownButton<int>(
                          value: _back,
                          items: [
                            const DropdownMenuItem(
                                value: -1, child: Text('All days')),
                            const DropdownMenuItem(
                                value: 0, child: Text('Today')),
                            const DropdownMenuItem(
                                value: 1, child: Text('Yesterday')),
                            for (var i = 2; i <= 7; i++)
                              DropdownMenuItem(
                                  value: i, child: Text('$i days ago')),
                          ],
                          onChanged: (v) => setState(() => _back = v!),
                        ),
                        DropdownButton<String>(
                          value: channels.contains(_channel) ? _channel : '',
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('All channels')),
                            for (final c in channels)
                              DropdownMenuItem(value: c, child: Text(c)),
                          ],
                          onChanged: (v) => setState(() => _channel = v!),
                        ),
                        _menu('Download selected (${selected.length})',
                            Icons.download_for_offline, 'auto-orders', selected),
                      ]),
                  if (list.isEmpty)
                    const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('No run here.')),
                  for (final r in list) ...[
                    const Divider(),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _picked.contains(r['id']),
                      onChanged: (v) => setState(() => v == true
                          ? _picked.add('${r['id']}')
                          : _picked.remove(r['id'])),
                      title: Text('${r['id']}  ·  ${whenText(n(r['at']))}'),
                      subtitle: Text([
                        '${(r['orders'] as List).length} processed, ${r['held']} held',
                        for (final f
                            in ((r['fails'] as List?) ?? const []).take(5))
                          '${(f as Map)['o']}: ${f['why']}',
                      ].join('\n')),
                    ),
                    ..._channels(r),
                  ],
                ]);
          },
        ),
      );
}
