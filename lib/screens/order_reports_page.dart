import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../widgets.dart';
import 'dashboard_screen.dart' show topSkus;
import 'returns_page.dart' show returnTab;

/// Sales, dispatch, returns and SKU performance as Excel files.
class OrderReportsPage extends StatefulWidget {
  const OrderReportsPage({super.key});

  @override
  State<OrderReportsPage> createState() => _OrderReportsPageState();
}

class _OrderReportsPageState extends State<OrderReportsPage> {
  int _days = 30;

  static const _head = ['Date', 'Order ID', 'Account', 'SKU', 'Qty', 'Amount', 'Status'];
  static List<Object?> _cells(Map<String, dynamic> o) => [
        for (final k in ['date', 'orderId', 'account', 'sku', 'qty', 'amount', 'status'])
          o[k]
      ];

  Future<void> _make(String file,
      List<List<Object?>> Function(List<Map<String, dynamic>>) build) async {
    final from = ymd(DateTime.now().subtract(Duration(days: _days - 1)));
    final got = await col('orders').where('date', isGreaterThanOrEqualTo: from).get();
    final rows = build([for (final d in got.docs) d.data()]);
    if (!mounted) return;
    if (rows.length < 2) return toast(context, 'Nothing to show in this report');
    await giveSheet(context, '$file-${today()}.xlsx', rows);
  }

  @override
  Widget build(BuildContext context) {
    final reports = <(String, String, List<List<Object?>> Function(List<Map<String, dynamic>>))>[
      ('Sales report', 'sales', (o) => [
            _head,
            for (final x in o)
              if (x['status'] != 'Cancelled') _cells(x)
          ]),
      ('Dispatch report', 'dispatch', (o) => [
            _head,
            for (final x in o)
              if (x['status'] == 'Shipped' || x['status'] == 'Delivered') _cells(x)
          ]),
      ('Returns report', 'returns', (o) => [
            _head,
            for (final x in o)
              if (returnTab(x) != null) _cells(x)
          ]),
      ('SKU performance', 'sku-performance', (o) => [
            ['SKU', 'Orders', 'Revenue'],
            for (final (sku, count, money) in topSkus(o, _days, DateTime.now()))
              [sku, count, money]
          ]),
    ];
    return ListView(padding: const EdgeInsets.all(20), children: [
      Wrap(spacing: 8, children: [
        for (final d in [7, 30, 90])
          ChoiceChip(
              label: Text('$d days'),
              selected: d == _days,
              onSelected: (_) => setState(() => _days = d)),
      ]),
      const SizedBox(height: 12),
      for (final (title, file, build) in reports)
        Card(
          child: ListTile(
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('Last $_days days, by order date'),
            trailing: OutlinedButton.icon(
                onPressed: () => _make(file, build),
                icon: const Icon(Icons.download),
                label: const Text('Excel')),
          ),
        ),
    ]);
  }
}
