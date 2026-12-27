import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../widgets.dart';
import '../report_runs.dart';
import 'daily_report.dart';
import 'dashboard_screen.dart' show topSkus;
import 'report_history.dart';
import 'returns_page.dart' show returnTab;

const reportHead = [
  'Date', 'Order ID', 'Account', 'SKU', 'Qty', 'Amount', 'Status'
];
List<Object?> reportCells(Map<String, dynamic> o) => [
      for (final k in [
        'date', 'orderId', 'account', 'sku', 'qty', 'amount', 'status'
      ])
        o[k]
    ];

typedef Report = (
  String,
  String,
  List<List<Object?>> Function(List<Map<String, dynamic>>)
);

/// (title, file name, rows) of each order report.
List<Report> orderReports(int days) {
  final reports = <(String, String, List<List<Object?>> Function(List<Map<String, dynamic>>))>[
      ('Sales report', 'sales', (o) => [
            reportHead,
            for (final x in o)
              if (x['status'] != 'Cancelled') reportCells(x)
          ]),
      ('Dispatch report', 'dispatch', (o) => [
            reportHead,
            for (final x in o)
              if (x['status'] == 'Shipped' || x['status'] == 'Delivered') reportCells(x)
          ]),
      ('Returns report', 'returns', (o) => [
            reportHead,
            for (final x in o)
              if (returnTab(x) != null) reportCells(x)
          ]),
      ('SKU performance', 'sku-performance', (o) => [
            ['SKU', 'Orders', 'Revenue'],
            for (final (sku, count, money) in topSkus(o, days, DateTime.now()))
              [sku, count, money]
          ]),
    ];
  return reports;
}

/// Sales, dispatch, returns and SKU performance as Excel files.
class OrderReportsPage extends StatefulWidget {
  const OrderReportsPage({super.key});

  @override
  State<OrderReportsPage> createState() => _OrderReportsPageState();
}

class _OrderReportsPageState extends State<OrderReportsPage> {
  int _days = 30;

  Future<void> _make(String title, String file) async {
    final rows = await orderReportRows(file, _days);
    if (!mounted) return;
    if (rows.length < 2) return toast(context, 'Nothing to show in this report');
    await giveSheet(context, '$file-${today()}.xlsx', rows);
    try {
      await saveReportRun(title, file, 'Last $_days days', rows, orders: true);
    } catch (e) {
      if (mounted) toast(context, 'Downloaded, but not kept in history: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final reports = orderReports(_days);
    return ListView(padding: const EdgeInsets.all(20), children: [
      Wrap(spacing: 8, children: [
        for (final d in [7, 30, 90])
          ChoiceChip(
              label: Text('$d days'),
              selected: d == _days,
              onSelected: (_) => setState(() => _days = d)),
      ]),
      const SizedBox(height: 12),
      DailyReportCard(
          reports: {for (final r in reports) r.$2: r.$1}),
      const SizedBox(height: 12),
      for (final (title, file, _) in reports)
        Card(
          child: ListTile(
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('Last $_days days, by order date'),
            trailing: OutlinedButton.icon(
                onPressed: () => _make(title, file),
                icon: const Icon(Icons.download),
                label: const Text('Excel')),
          ),
        ),
      const SizedBox(height: 12),
      const ReportSchedules(),
      const SizedBox(height: 12),
      const ReportHistory(),
    ]);
  }
}
