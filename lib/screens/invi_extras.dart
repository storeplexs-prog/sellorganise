import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../ui.dart';
import '../widgets.dart';
import 'dashboard_screen.dart' show topSkus;

/// For buttons that only a marketplace API can do. Nothing is faked.
Future<void> needsApi(BuildContext context, String what) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(what),
        content: const Text(
            'This needs the marketplace API. It will start working once that '
            'API is added in Channels and connected. Nothing was done now.'),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK')),
        ],
      ),
    );

/// Orders and revenue of one day (yyyy-mm-dd), cancelled ones left out.
(int, num) dayTotals(Iterable<Map<String, dynamic>> orders, String day) {
  final of = [
    for (final o in oncePerLine(orders))
      if (s(o['date']).startsWith(day) && s(o['status']) != 'Cancelled') o
  ];
  return (orderCount(of), of.fold<num>(0, (a, o) => a + n(o['amount'])));
}

/// 'due', 'late' or '' for an order still here, from its dispatch-by date.
String slaState(Map<String, dynamic> o, DateTime now) {
  final by = s(o['shipBy']);
  final st = s(o['status']);
  if (by.length < 10 || (st != 'Pending' && st != 'Ready to ship')) return '';
  final c = by.substring(0, 10).compareTo(ymd(now));
  return c < 0 ? 'late' : (c == 0 ? 'due' : '');
}

/// Today against yesterday, fulfilment alerts and the last 7 days by account.
class TodayPanel extends StatelessWidget {
  const TodayPanel(
      {super.key,
      required this.orders,
      required this.failed,
      required this.onOpen});
  final List<Map<String, dynamic>> orders;
  final int failed;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today_ = ymd(now);
    final (count, money) = dayTotals(orders, today_);
    final (oldCount, oldMoney) =
        dayTotals(orders, ymd(now.subtract(const Duration(days: 1))));
    final cancelled = [
      for (final o in orders)
        if (s(o['status']) == 'Cancelled' && s(o['date']).startsWith(today_)) o
    ];
    final pending = orderCount(orders.where(
        (o) => s(o['status']) == 'Pending' || s(o['status']) == 'Ready to ship'));
    int sla(String state) =>
        orderCount(orders.where((o) => slaState(o, now) == state));
    final from = ymd(now.subtract(const Duration(days: 6)));
    final accounts = <String, List<Map<String, dynamic>>>{};
    for (final o in oncePerLine(orders)) {
      if (s(o['date']).compareTo(from) >= 0 && s(o['status']) != 'Cancelled') {
        (accounts[s(o['account'])] ??= []).add(o);
      }
    }
    final best = topSkus(orders, 7, now);

    Widget figure(String label, String value, String note,
            [VoidCallback? tap]) =>
        StatCard(label: label, value: value, onTap: tap, width: 170);

    return Column(children: [
      AppCard(
        title: 'Today',
        subtitle: 'Yesterday: $oldCount orders, ${rs(oldMoney)}'
            '${best.isEmpty ? '' : ' · Best seller: ${best.first.$1}'}',
        child: Wrap(spacing: 10, runSpacing: 10, children: [
          figure('Orders today', '$count', ''),
          figure('Revenue today', rs(money), ''),
          figure('Cancelled today', '${orderCount(cancelled)}', '', () async {
            if (cancelled.isEmpty) {
              return toast(context, 'No cancelled order today');
            }
            await giveSheet(context, 'cancelled-$today_.xlsx', [
              ['Order ID', 'Account', 'SKU', 'Qty', 'Amount'],
              for (final o in cancelled)
                [o['orderId'], o['account'], o['sku'], o['qty'], o['amount']],
            ]);
          }),
          figure('Pending shipments', '$pending', '',
              () => onOpen('Shipments')),
          figure('SLA breaching today', '${sla('due')}', '',
              () => onOpen('Shipments')),
          figure('SLA breached', '${sla('late')}', '',
              () => onOpen('Shipments')),
          figure('Failed orders', '$failed', '', () => onOpen('Shipments')),
        ]),
      ),
      const SizedBox(height: 12),
      AppCard(
        title: 'Channels, last 7 days',
        child: accounts.isEmpty
            ? const Text('No orders in the last 7 days.')
            : Column(children: [
                for (final e in accounts.entries.toList()
                  ..sort((a, b) => b.value.length.compareTo(a.value.length)))
                  ListTile(
                    dense: true,
                    title: Text(e.key.isEmpty ? 'No account' : e.key),
                    subtitle: Text('${orderCount(e.value)} orders'),
                    trailing: Text(rs(e.value
                        .fold<num>(0, (a, o) => a + n(o['amount'])))),
                  ),
              ]),
      ),
    ]);
  }
}
