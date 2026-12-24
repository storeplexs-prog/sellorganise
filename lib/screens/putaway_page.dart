import 'package:flutter/material.dart';

import '../bulk.dart';
import '../data.dart';
import '../widgets.dart';
import 'returns_page.dart';

/// Where a received return stands: 'Pending' until it is back on its shelf.
String? putawayTab(Map<String, dynamic> o) {
  if (returnTab(o) != 'Received') return null;
  return s(o['putaway']).isEmpty ? 'Pending' : 'Completed';
}

/// Received returns waiting to be put back on the shelf.
class PutawayPage extends StatefulWidget {
  const PutawayPage({super.key});

  @override
  State<PutawayPage> createState() => _PutawayPageState();
}

class _PutawayPageState extends State<PutawayPage> {
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: QueryList(
          query: col('orders')
              .where('status', whereIn: ['RTO', 'Customer return']),
          builder: (context, docs) {
            List<Doc> at(String tab) =>
                [for (final d in docs) if (putawayTab(d.data()) == tab) d];
            return Column(children: [
              TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    Tab(text: 'Pending (${at('Pending').length})'),
                    Tab(text: 'Completed (${at('Completed').length})'),
                  ]),
              Expanded(
                child: TabBarView(children: [
                  _list(at('Pending'), pending: true),
                  _list(at('Completed'), pending: false),
                ]),
              ),
            ]);
          },
        ),
      );

  Widget _list(List<Doc> list, {required bool pending}) {
    if (list.isEmpty) {
      return EmptyState(
          pending ? 'Nothing to put away.' : 'Nothing put away yet.',
          icon: Icons.move_to_inbox_outlined,
          hint: pending ? 'Received returns show up here.' : null);
    }
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      if (pending)
        BulkBar<Doc>(
          rows: list,
          keyOf: (d) => d.id,
          picked: _picked,
          onChanged: () => setState(() {}),
          actions: [
            BulkAction('Mark put away', Icons.check, (r) async {
              await writeMany(
                  r.map((d) => d.reference), {'putaway': today()});
              return true;
            }),
          ],
        ),
      for (final d in list)
        _row(d, pending),
    ]);
  }

  Widget _row(Doc d, bool pending) {
    final o = d.data();
    final card = Card(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: ListTile(
        title: Text('${s(o['sku'])} × ${n(o['qty']).toStringAsFixed(0)}'),
        subtitle: Text([s(o['orderId']), s(o['account']), s(o['status'])]
            .join(' · ')),
      ),
    );
    if (!pending) return card;
    return Pickable(
        key: ValueKey(d.id),
        id: d.id,
        picked: _picked,
        onChanged: () => setState(() {}),
        child: card);
  }
}
