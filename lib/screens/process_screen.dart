import 'package:flutter/material.dart';

import '../bulk.dart';
import '../data.dart';
import '../ims/files.dart';
import '../ims/logic.dart';
import '../ui.dart';
import '../widgets.dart';
import 'tasks_screen.dart' show AccountFilter;

/// SKU -> total pieces to pick, biggest first.
List<(String, num, int)> pickList(Iterable<Map<String, dynamic>> orders) {
  final qty = <String, num>{}, count = <String, int>{};
  for (final o in orders) {
    final sku = s(o['sku']).isEmpty ? 'No SKU' : s(o['sku']);
    qty[sku] = (qty[sku] ?? 0) + (n(o['qty']) <= 0 ? 1 : n(o['qty']));
    count[sku] = (count[sku] ?? 0) + 1;
  }
  return [for (final k in qty.keys) (k, qty[k]!, count[k]!)]
    ..sort((a, b) => b.$2.compareTo(a.$2));
}

/// Orders waiting to be packed or handed over, oldest first.
class ProcessScreen extends StatefulWidget {
  const ProcessScreen({super.key});

  @override
  State<ProcessScreen> createState() => _ProcessScreenState();
}

class _ProcessScreenState extends State<ProcessScreen> {
  String _account = allAccounts;
  final _picked = <String>{};
  Map<String, Msku> _masters = const {};
  Map<String, String> _links = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final m = await col('masterSkus').get();
      final l = await col('listingMap').get();
      if (!mounted) return;
      setState(() {
        _masters = {for (final d in m.docs) d.id: Msku.fromMap(d.id, d.data())};
        _links = {
          for (final d in l.docs)
            '${s(d.data()['account'])}|${s(d.data()['sku'])}'.toLowerCase():
                s(d.data()['master'])
        };
      });
    } catch (e) {
      if (mounted) toast(context, 'Stock not loaded: $e');
    }
  }

  /// What the stock says about one order.
  String _stock(Map<String, dynamic> o) {
    final sku = s(o['sku']).trim();
    final linked = _links['${s(o['account'])}|$sku'.toLowerCase()];
    final code = (linked ?? '').isNotEmpty ? linked : findCode(sku, _masters.keys);
    final m = code == null ? null : _masters[code];
    if (m == null) return 'SKU not linked';
    final have = sellable(m, _masters, const {});
    if (have == null) return 'Stock not counted';
    return have < n(o['qty']) ? 'Only $have in stock' : 'In stock: $have';
  }

  @override
  Widget build(BuildContext context) => AccountsBuilder(
        builder: (context, accounts) => DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Process orders'),
              bottom: const TabBar(tabs: [Tab(text: 'To pack'), Tab(text: 'To hand over')]),
            ),
            body: QueryList(
              query: col('orders').where('status', whereIn: ['Pending', 'Ready to ship']),
              builder: (context, docs) {
                final mine = [
                  for (final d in docs)
                    if (_account == allAccounts || s(d.data()['account']) == _account) d
                ]..sort((a, b) => s(a.data()['date']).compareTo(s(b.data()['date'])));
                return Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                    child: AccountFilter(
                        accounts: accounts,
                        value: _account,
                        onChanged: (v) => setState(() {
                              _account = v;
                              _picked.clear();
                            })),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                        'This updates the app and stock. Pack and confirm on the marketplace too.',
                        style: TextStyle(color: AppColors.muted, fontSize: 12)),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: TabBarView(children: [
                      _list(mine, 'Pending', 'Mark packed', 'Ready to ship'),
                      _list(mine, 'Ready to ship', 'Mark shipped', 'Shipped'),
                    ]),
                  ),
                ]);
              },
            ),
          ),
        ),
      );

  Widget _list(List<Doc> all, String status, String action, String next) {
    final list = [for (final d in all) if (s(d.data()['status']) == status) d];
    if (list.isEmpty) return const Center(child: Text('Nothing waiting.'));
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      BulkBar<Doc>(
        rows: list,
        keyOf: (d) => d.id,
        picked: _picked,
        onChanged: () => setState(() {}),
        actions: [
          BulkAction(action, Icons.check, (r) async {
            await writeMany(r.map((d) => d.reference), {'status': next});
            return true;
          }),
          BulkAction('Pick list', Icons.download, (r) async {
            await giveSheet(context, 'pick-list-${today()}.xlsx', [
              ['SKU', 'Pieces', 'Orders'],
              for (final (sku, qty, count) in pickList(r.map((d) => d.data())))
                [sku, qty, count],
            ]);
            return false;
          }),
        ],
      ),
      for (final d in list)
        Pickable(
          key: ValueKey(d.id),
          id: d.id,
          picked: _picked,
          onChanged: () => setState(() {}),
          child: Card(
            margin: const EdgeInsets.fromLTRB(4, 4, 16, 4),
            child: ListTile(
              title: Text('${s(d.data()['sku'])} × ${n(d.data()['qty']).toStringAsFixed(0)}'),
              subtitle: Text([
                s(d.data()['orderId']),
                s(d.data()['account']),
                _stock(d.data()),
              ].join(' · ')),
              trailing: TextButton(
                  onPressed: () => d.reference.update({'status': next}),
                  child: Text(action)),
            ),
          ),
        ),
    ]);
  }
}
