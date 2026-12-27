import 'package:flutter/material.dart';

import '../bulk.dart';
import '../data.dart';
import '../ims/order_logic.dart' show isPacked;
import '../widgets.dart';
import 'dispatch_page.dart' show splitIds;
import 'returns_page.dart';

/// Where a received return stands: 'Pending' until it is back on its shelf.
String? putawayTab(Map<String, dynamic> o) {
  // A cancelled parcel that was already made up waits here by itself.
  final cancelled = s(o['status']) == 'Cancelled' &&
      (s(o['putawayAsked']).isNotEmpty ||
          s(o['putaway']).isNotEmpty ||
          (isPacked(o) && s(o['stockMove']) == 'out'));
  if (returnTab(o) != 'Received' && !cancelled) return null;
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
              .where('status', whereIn: ['RTO', 'Customer return', 'Cancelled']),
          builder: (context, docs) {
            List<Doc> at(String tab) =>
                [for (final d in docs) if (putawayTab(d.data()) == tab) d];
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                      onPressed: () => _create(context, docs),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Create putaway')),
                ),
              ),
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

  /// Puts cancelled orders and received returns on the pending list, from
  /// pasted or scanned IDs.
  Future<void> _create(BuildContext context, List<Doc> docs) async {
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create putaway'),
        content: SizedBox(
          width: 420,
          child: TextField(
              controller: text,
              autofocus: true,
              minLines: 6,
              maxLines: 12,
              decoration: const InputDecoration(
                  hintText:
                      'Scan or paste order or tracking IDs, one on each line')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Create')),
        ],
      ),
    );
    if (ok != true) return;
    final ids = {for (final id in splitIds(text.text)) id.toLowerCase()};
    final found = <String>{};
    final add = <Doc>[];
    for (final d in docs) {
      final keys = [
        s(d.data()['orderId']).toLowerCase(),
        s(d.data()['tracking']).toLowerCase()
      ].where(ids.contains);
      if (keys.isEmpty) continue;
      found.addAll(keys);
      if (s(d.data()['status']) == 'Cancelled') add.add(d);
    }
    await writeMany(
        add.map((d) => d.reference), {'putawayAsked': today()});
    if (context.mounted) {
      final missing = ids.difference(found);
      toast(
          context,
          '${add.length} cancelled order lines added'
          '${missing.isEmpty ? '' : '. Not found: ${missing.join(', ')}'}');
    }
  }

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
