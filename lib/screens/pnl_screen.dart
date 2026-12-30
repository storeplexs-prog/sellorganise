import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../team.dart';
import 'pnl_kharcha.dart';
import '../widgets.dart';
import 'tasks_screen.dart' show AccountFilter;
import '../bulk.dart';
import '../ims/files.dart';
import '../trash.dart';

List<FieldSpec> pnlFields(List<String> accounts) => [
      FieldSpec('account', 'Account',
          type: FieldType.choice, options: accounts),
      const FieldSpec('period', 'Period (e.g. Dec 2026)', required: true),
      const FieldSpec('orders', 'Orders', type: FieldType.number),
      const FieldSpec('sales', 'Sales / order amount (₹)',
          type: FieldType.number),
      const FieldSpec('returns', 'Returns & RTO loss (₹)',
          type: FieldType.number),
      const FieldSpec('fees', 'Fees & commission (₹)', type: FieldType.number),
      const FieldSpec('shipping', 'Shipping (₹)', type: FieldType.number),
      const FieldSpec('productCost', 'Product cost (₹)',
          type: FieldType.number),
      const FieldSpec('packing', 'Packing (₹)', type: FieldType.number),
      const FieldSpec('ads', 'Ads (₹)', type: FieldType.number),
      const FieldSpec('notes', 'Notes', type: FieldType.multiline),
    ];

Future<void> addOrEditPnl(BuildContext context, List<String> accounts,
    {Doc? doc}) async {
  final out = await showRecordForm(
    context,
    title: doc == null ? 'New sales entry' : 'Edit sales entry',
    fields: pnlFields(accounts),
    initial: doc?.data(),
    onDelete: doc == null ? null : () => trashDocs([doc.reference]),
  );
  if (out == null) return;
  if (doc == null) {
    await col('pnl').add({...out, 'createdAt': FieldValue.serverTimestamp()});
  } else {
    await doc.reference.update(out);
  }
}

class PnlScreen extends StatefulWidget {
  const PnlScreen({super.key});

  @override
  State<PnlScreen> createState() => _PnlScreenState();
}

class _PnlScreenState extends State<PnlScreen> {
  String _account = allAccounts;
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) {
    return AccountsBuilder(builder: (context, accounts) {
      return Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => addOrEditPnl(context, accounts),
          icon: const Icon(Icons.add),
          label: const Text('Sales entry'),
        ),
        body: QueryList(
          query: col('pnl').orderBy('createdAt', descending: true),
          builder: (context, docs) {
            final list = docs
                .where((d) =>
                    _account == allAccounts ||
                    s(d.data()['account']) == _account)
                .toList();
            num sales = 0, costs = 0, orders = 0;
            for (final d in list) {
              final e = d.data();
              sales += n(e['sales']);
              costs += n(e['sales']) - profitOf(e);
              orders += n(e['orders']);
            }
            final profit = sales - costs;
            return ListView(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 96),
              children: [
                AccountFilter(
                  accounts: accounts,
                  value: _account,
                  onChanged: (v) => setState(() => _account = v),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 4, runSpacing: 4, children: [
                  StatCard(
                      label: 'Orders',
                      value: orders.toStringAsFixed(0),
                      icon: Icons.receipt_long),
                  StatCard(
                      label: 'Sales',
                      value: rs(sales),
                      icon: Icons.trending_up),
                  StatCard(
                      label: 'All costs',
                      value: rs(costs),
                      icon: Icons.trending_down,
                      color: Colors.orange),
                  StatCard(
                      label: profit >= 0 ? 'Profit' : 'Loss',
                      value: rs(profit),
                      icon: Icons.account_balance_wallet_outlined,
                      color: profit >= 0 ? Colors.green : Colors.red),
                ]),
                const SizedBox(height: 8),
                // Kharcha is of the whole business, not of one account.
                if (_account == allAccounts && me?.isAdmin != false)
                  PnlKharcha(sales: [for (final d in docs) d.data()]),
                BulkBar<Doc>(
                  rows: list,
                  keyOf: (d) => d.id,
                  picked: _picked,
                  onChanged: () => setState(() {}),
                  actions: [
                    BulkAction('Excel', Icons.download, (r) async {
                      final keys = [for (final f in pnlFields(accounts)) f.key];
                      await giveSheet(context, 'sales-${today()}.xlsx', [
                        [for (final f in pnlFields(accounts)) f.label],
                        for (final d in r) [for (final k in keys) d.data()[k]],
                      ]);
                      return true;
                    }),
                    BulkAction('Delete', Icons.delete_outline, (r) async {
                      if (!await confirm(context,
                          'Delete ${r.length} entries? You can restore them from Settings.')) {
                        return false;
                      }
                      await writeMany(r.map((d) => d.reference), null);
                      return true;
                    }),
                  ],
                ),
                if (list.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('No sales entries yet.')),
                  ),
                for (final d in list)
                  Pickable(
                      key: ValueKey(d.id),
                      id: d.id,
                      picked: _picked,
                      onChanged: () => setState(() {}),
                      child: _card(context, d, accounts)),
              ],
            );
          },
        ),
      );
    });
  }

  Widget _card(BuildContext context, Doc d, List<String> accounts) {
    final e = d.data();
    final sales = n(e['sales']);
    final p = profitOf(e);
    final margin = sales == 0 ? null : p / sales * 100;
    final missingCost = n(e['productCost']) == 0;
    Widget row(String l, num v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Row(children: [
            Expanded(child: Text(l)),
            Text(rs(v)),
          ]),
        );
    return Card(
      child: InkWell(
        onTap: () => addOrEditPnl(context, accounts, doc: d),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text(s(e['account']),
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                Pill(s(e['period']), Theme.of(context).colorScheme.primary),
              ]),
              const SizedBox(height: 8),
              row('Sales (${n(e['orders']).toStringAsFixed(0)} orders)', sales),
              if (n(e['returns']) != 0) row('Returns & RTO', -n(e['returns'])),
              if (n(e['fees']) != 0) row('Fees & commission', -n(e['fees'])),
              if (n(e['shipping']) != 0) row('Shipping', -n(e['shipping'])),
              if (n(e['productCost']) != 0)
                row('Product cost', -n(e['productCost'])),
              if (n(e['packing']) != 0) row('Packing', -n(e['packing'])),
              if (n(e['ads']) != 0) row('Ads', -n(e['ads'])),
              const Divider(),
              Row(children: [
                Expanded(
                  child: Text(p >= 0 ? 'Profit' : 'Loss',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                Text(
                  '${rs(p)}${margin == null ? '' : '  (${margin.toStringAsFixed(1)}%)'}',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: p >= 0 ? Colors.green : Colors.red),
                ),
              ]),
              if (missingCost)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('Add product cost to see real profit.',
                      style: TextStyle(color: Colors.orange)),
                ),
              if (s(e['notes']).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(s(e['notes']),
                      style: Theme.of(context).textTheme.bodySmall),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
