import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data.dart';
import '../../ims/files.dart';
import '../../ims/logic.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'common.dart';

final _when = DateFormat('d MMM yyyy, h:mm a');
String whenText(dynamic t) =>
    t is Timestamp ? _when.format(t.toDate()) : 'Just now';

List<Object?> logCells(Map<String, dynamic> m) => [
      whenText(m['at']), s(m['code']), s(m['type']), s(m['shelf']),
      m['good'] == false ? 'Unsellable' : 'Good',
      n(m['qty']), n(m['stock']), s(m['note']), s(m['source']), s(m['by']),
    ];
const logHeader = <Object?>[
  'Date', 'Master SKU', 'Type', 'Shelf', 'Inventory Type', 'Qty',
  'Stock After', 'Comment', 'Source', 'Updated By'
];

/// Inventory Adjustment Logs: who changed what, and when.
class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  String _q = '';
  String _type = '';
  int _limit = 200;

  @override
  Widget build(BuildContext context) => QueryList(
        key: ValueKey(_limit),
        query: col('stockMoves').orderBy('at', descending: true).limit(_limit),
        builder: (context, docs) {
          final list = docs.map((d) => d.data()).where((m) {
            if (_type.isNotEmpty && s(m['type']) != _type) return false;
            return _q.isEmpty ||
                '${s(m['code'])} ${s(m['note'])} ${s(m['by'])} ${s(m['shelf'])}'
                    .toLowerCase()
                    .contains(_q);
          }).toList();
          return Column(children: [
            ToolBar(children: [
              SearchBox(
                  hint: 'SKU, shelf, comment, person',
                  onChanged: (v) => setState(() => _q = v)),
              Drop<String>(
                width: 180,
                label: 'Type',
                value: _type,
                items: {
                  '': 'All types',
                  for (final t in AdjType.values) t.label: t.label,
                  'Kit Production': 'Kit Production',
                },
                onChanged: (v) => setState(() => _type = v),
              ),
              BusyButton(
                outlined: true,
                icon: Icons.download,
                label: 'Excel',
                onPressed: list.isEmpty
                    ? null
                    : () => giveSheet(context, 'stock-log-${today()}.xlsx',
                        [logHeader, for (final m in list) logCells(m)]),
              ),
            ]),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(top: 4, bottom: 40),
                itemCount: list.length + 1,
                itemBuilder: (context, i) {
                  if (i == list.length) {
                    if (docs.length >= _limit) {
                      return Center(
                        child: TextButton(
                            onPressed: () => setState(() => _limit += 300),
                            child: const Text('Load older')),
                      );
                    }
                    return list.isEmpty
                        ? const EmptyNote('No stock changes yet.')
                        : const SizedBox.shrink();
                  }
                  final m = list[i];
                  final q = n(m['qty']);
                  return RowCard(
                    title: s(m['code']),
                    subtitle: [
                      whenText(m['at']),
                      if (s(m['by']).isNotEmpty) s(m['by']),
                      if (s(m['source']).isNotEmpty) s(m['source']),
                      if (s(m['note']).isNotEmpty) s(m['note']),
                    ].join(' · '),
                    right: [
                      Pill(s(m['type']), AppColors.blue),
                      Pill(s(m['shelf']), AppColors.muted),
                      if (m['good'] == false)
                        const Pill('Unsellable', AppColors.amber),
                      Figure('Qty', '${q > 0 ? '+' : ''}${qtyText(q)}',
                          color: q < 0 ? AppColors.red : AppColors.green),
                      Figure('Stock', qtyText(n(m['stock']))),
                    ],
                  );
                },
              ),
            ),
          ]);
        },
      );
}
