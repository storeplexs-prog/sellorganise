import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../ims/order_logic.dart' show fromApi;
import '../data.dart';
import '../widgets.dart';
import 'tasks_screen.dart' show AccountFilter;
import '../bulk.dart';
import '../ims/files.dart';
import 'ims/common.dart' show pickFrom;
import '../trash.dart';
import 'process_screen.dart';
import 'report_upload_page.dart';
import 'returns_page.dart' show isReturn;
import '../listing_photo.dart';

List<FieldSpec> orderFields(List<String> accounts) => [
      const FieldSpec('orderId', 'Order / sub-order ID', required: true),
      FieldSpec('account', 'Account',
          type: FieldType.choice, options: accounts),
      const FieldSpec('sku', 'SKU'),
      const FieldSpec('qty', 'Quantity', type: FieldType.number),
      const FieldSpec('amount', 'Amount (₹)', type: FieldType.number),
      const FieldSpec('date', 'Order date',
          type: FieldType.date, required: true),
      const FieldSpec('status', 'Status',
          type: FieldType.choice, options: orderStatuses),
      const FieldSpec('notes', 'Notes / return reason',
          type: FieldType.multiline),
    ];

Future<void> addOrEditOrder(BuildContext context, List<String> accounts,
    {Doc? doc}) async {
  final out = await showRecordForm(
    context,
    title: doc == null ? 'New order' : 'Edit order',
    fields: orderFields(accounts),
    initial: doc?.data() ?? {'qty': 1, 'status': 'Pending'},
    onDelete: doc == null ? null : () => trashDocs([doc.reference]),
  );
  if (out == null) return;
  if (doc == null) {
    await col('orders').add({...out, 'createdAt': FieldValue.serverTimestamp()});
  } else {
    await doc.reference.update(out);
  }
}

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  String _account = allAccounts;
  String? _status;
  String _search = '';
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) {
    return AccountsBuilder(builder: (context, accounts) {
      return Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => addOrEditOrder(context, accounts),
          icon: const Icon(Icons.add),
          label: const Text('Order'),
        ),
        body: QueryList(
          query: col('orders').orderBy('date', descending: true).limit(1000),
          builder: (context, docs) {
            final byAccount = docs
                .where((d) =>
                    _account == allAccounts ||
                    s(d.data()['account']) == _account)
                .toList();
            final lines = oncePerLine(byAccount.map((d) => d.data()));
            final counts = <String, int>{
              for (final st in orderStatuses)
                st: orderCount(lines.where((o) => s(o['status']) == st))
            };
            final delivered = lines
                .where((o) => s(o['status']) == 'Delivered')
                .fold<num>(0, (a, o) => a + n(o['amount']));
            final list = byAccount.where((d) {
              final o = d.data();
              if (_status != null && s(o['status']) != _status) return false;
              if (_search.isNotEmpty &&
                  !'${s(o['orderId'])} ${s(o['sku'])}'
                      .toLowerCase()
                      .contains(_search)) {
                return false;
              }
              return true;
            }).toList();
            // Returns still on the way count too, as on the Returns page.
            final returns = orderCount(lines.where(isReturn));
            final finished = returns +
                orderCount(lines.where(
                    (o) => s(o['status']) == 'Delivered' && !isReturn(o)));

            return ListView(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 96),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 240,
                      child: TextField(
                        decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'Search order ID or SKU'),
                        onChanged: (v) =>
                            setState(() => _search = v.trim().toLowerCase()),
                      ),
                    ),
                    AccountFilter(
                      accounts: accounts,
                      value: _account,
                      onChanged: (v) => setState(() => _account = v),
                    ),
                    FilledButton.icon(
                        onPressed: () => Navigator.push(context,
                            MaterialPageRoute(builder: (_) => const ProcessScreen())),
                        icon: const Icon(Icons.inventory_2_outlined, size: 18),
                        label: const Text('Process orders')),
                    OutlinedButton.icon(
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => Scaffold(
                                    appBar: AppBar(
                                        title: const Text('Panel reports')),
                                    body: const ReportUploadPage()))),
                        icon: const Icon(Icons.upload_file, size: 18),
                        label: const Text('Upload orders / returns')),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 4, runSpacing: 4, children: [
                  StatCard(
                      label: 'Orders',
                      value: '${orderCount(lines)}',
                      icon: Icons.receipt_long),
                  StatCard(
                      label: 'Delivered amount',
                      value: rs(delivered),
                      icon: Icons.check_circle_outline,
                      color: Colors.green),
                  StatCard(
                      label: 'Returns + RTO',
                      value:
                          '$returns${finished == 0 ? '' : ' (${(returns / finished * 100).toStringAsFixed(0)}%)'}',
                      icon: Icons.assignment_return_outlined,
                      color: Colors.red),
                ]),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  ChoiceChip(
                    label: Text('All (${byAccount.length})'),
                    selected: _status == null,
                    onSelected: (_) => setState(() => _status = null),
                  ),
                  for (final st in orderStatuses)
                    ChoiceChip(
                      label: Text('$st (${counts[st] ?? 0})'),
                      selected: _status == st,
                      onSelected: (_) => setState(() => _status = st),
                    ),
                ]),
                const SizedBox(height: 8),
                BulkBar<Doc>(
                  rows: list,
                  keyOf: (d) => d.id,
                  picked: _picked,
                  onChanged: () => setState(() {}),
                  actions: [
                    BulkAction('Change status', Icons.flag_outlined, (r) async {
                      final v = await pickFrom(
                          context,
                          'Status for ${r.length} orders',
                          {for (final x in orderStatuses) x: ''});
                      if (v == null) return false;
                      await writeMany([
                        for (final d in r)
                          if (!fromApi(d.data())) d.reference
                      ], {'status': v});
                      return true;
                    }),
                    BulkAction('Damaged return', Icons.broken_image_outlined,
                        (r) async {
                      if (!await confirm(context,
                          'Mark ${r.length} orders as returned damaged?')) {
                        return false;
                      }
                      await writeMany(r.map((d) => d.reference),
                          {'status': 'Customer return', 'damaged': true});
                      return true;
                    }),
                    BulkAction('Excel', Icons.download, (r) async {
                      await giveSheet(context, 'orders-${today()}.xlsx', [
                        ['Order ID', 'Account', 'SKU', 'Qty', 'Amount', 'Date', 'Status', 'Notes'],
                        for (final d in r)
                          [
                            for (final k in ['orderId', 'account', 'sku', 'qty', 'amount'])
                              d.data()[k],
                            parseDate(d.data()['date']) == null
                                ? ''
                                : dayFmt.format(parseDate(d.data()['date'])!),
                            s(d.data()['status']),
                            s(d.data()['notes']),
                          ],
                      ]);
                      return true;
                    }),
                    BulkAction('Delete', Icons.delete_outline, (r) async {
                      if (!await confirm(context,
                          'Delete ${r.length} orders? Marketplace API orders are kept. You can restore the others from Settings.')) {
                        return false;
                      }
                      await writeMany([
                        for (final d in r)
                          if (!fromApi(d.data())) d.reference
                      ], null);
                      return true;
                    }),
                  ],
                ),
                if (list.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: EmptyState('No orders here.'),
                  ),
                for (final d in list)
                  Pickable(
                      key: ValueKey(d.id),
                      id: d.id,
                      picked: _picked,
                      onChanged: () => setState(() {}),
                      child: _tile(context, d, accounts)),
              ],
            );
          },
        ),
      );
    });
  }

  Widget _tile(BuildContext context, Doc d, List<String> accounts) {
    final o = d.data();
    final st = s(o['status']);
    final date = parseDate(o['date']);
    return Card(
      child: ListTile(
        leading: ListingPhoto(s(o['account']), s(o['sku']), size: 44),
        title: Text(s(o['orderId'])),
        subtitle: Text([
          s(o['account']),
          if (s(o['sku']).isNotEmpty) '${s(o['sku'])} × ${n(o['qty']).toStringAsFixed(0)}',
          if (o['amount'] != null) rs(n(o['amount'])),
          if (date != null) dayFmt.format(date),
          if (s(o['notes']).isNotEmpty) s(o['notes']),
        ].join(' · ')),
        onTap: fromApi(o)
            ? () => toast(context,
                'This order comes from the marketplace and updates by itself')
            : () => addOrEditOrder(context, accounts, doc: d),
        trailing: fromApi(o)
            ? Pill(st, orderStatusColor(st))
            : PopupMenuButton<String>(
          tooltip: 'Change status',
          onSelected: (v) => d.reference.update(stamped({'status': v})),
          itemBuilder: (_) => [
            for (final x in orderStatuses)
              PopupMenuItem(value: x, child: Text(x)),
          ],
          child: Pill(st, orderStatusColor(st)),
        ),
      ),
    );
  }
}
