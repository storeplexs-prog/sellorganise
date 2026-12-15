import 'package:flutter/material.dart';

import '../data.dart';
import '../widgets.dart';
import 'products_screen.dart' show isLowStock;
import 'tasks_screen.dart' show taskDone;

/// Home: today's work and the main numbers across all accounts.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.onOpen});

  /// Opens a tab: 1 Tasks, 2 Sales & P&L, 3 Products, 4 Orders.
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final t0 = today();
    Widget heading(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
          child: Text(t,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold)),
        );

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text('Good day! Here is your business today.',
            style: Theme.of(context).textTheme.titleLarge),
        Text(dayFmt.format(DateTime.now())),
        heading('Tasks'),
        SizedBox(
          height: 130,
          child: QueryList(
            query: col('tasks'),
            builder: (context, docs) {
              var todayOpen = 0, overdue = 0, doneToday = 0;
              final todayList = <String>[];
              for (final d in docs) {
                final t = d.data();
                final done = taskDone(t, t0);
                final daily = t['daily'] == true;
                final date = s(t['date']);
                final isToday = daily || date == t0;
                if (isToday && done) doneToday++;
                if (isToday && !done) {
                  todayOpen++;
                  if (todayList.length < 3) todayList.add(s(t['title']));
                }
                if (!daily && date.isNotEmpty && date.compareTo(t0) < 0 && !done) {
                  overdue++;
                }
              }
              return ListView(scrollDirection: Axis.horizontal, children: [
                StatCard(
                    label: 'To do today',
                    value: '$todayOpen',
                    icon: Icons.checklist,
                    onTap: () => onOpen(1)),
                StatCard(
                    label: 'Overdue',
                    value: '$overdue',
                    icon: Icons.warning_amber,
                    color: overdue > 0 ? Colors.red : Colors.green,
                    onTap: () => onOpen(1)),
                StatCard(
                    label: 'Done today',
                    value: '$doneToday',
                    icon: Icons.task_alt,
                    color: Colors.green,
                    onTap: () => onOpen(1)),
              ]);
            },
          ),
        ),
        heading('Sales & profit'),
        SizedBox(
          height: 130,
          child: QueryList(
            query: col('pnl'),
            builder: (context, docs) {
              num sales = 0, profit = 0;
              for (final d in docs) {
                sales += n(d.data()['sales']);
                profit += profitOf(d.data());
              }
              return ListView(scrollDirection: Axis.horizontal, children: [
                StatCard(
                    label: 'Sales (all entries)',
                    value: rs(sales),
                    icon: Icons.trending_up,
                    onTap: () => onOpen(2)),
                StatCard(
                    label: profit >= 0 ? 'Profit' : 'Loss',
                    value: rs(profit),
                    icon: Icons.account_balance_wallet_outlined,
                    color: profit >= 0 ? Colors.green : Colors.red,
                    onTap: () => onOpen(2)),
              ]);
            },
          ),
        ),
        heading('Orders'),
        SizedBox(
          height: 130,
          child: QueryList(
            query: col('orders'),
            builder: (context, docs) {
              var pending = 0, shipped = 0, returns = 0;
              for (final d in docs) {
                final st = s(d.data()['status']);
                if (st == 'Pending' || st == 'Ready to ship') pending++;
                if (st == 'Shipped') shipped++;
                if (st == 'RTO' || st == 'Customer return') returns++;
              }
              return ListView(scrollDirection: Axis.horizontal, children: [
                StatCard(
                    label: 'To dispatch',
                    value: '$pending',
                    icon: Icons.inventory,
                    color: pending > 0 ? Colors.orange : Colors.green,
                    onTap: () => onOpen(4)),
                StatCard(
                    label: 'Shipped',
                    value: '$shipped',
                    icon: Icons.local_shipping_outlined,
                    color: Colors.blue,
                    onTap: () => onOpen(4)),
                StatCard(
                    label: 'Returns + RTO',
                    value: '$returns',
                    icon: Icons.assignment_return_outlined,
                    color: Colors.red,
                    onTap: () => onOpen(4)),
              ]);
            },
          ),
        ),
        heading('Stock'),
        QueryList(
          query: col('products'),
          builder: (context, docs) {
            final low = docs.where((d) => isLowStock(d.data())).toList();
            final noCost = docs.where((d) => d.data()['cost'] == null).length;
            return Card(
              child: Column(children: [
                ListTile(
                  leading: Icon(Icons.inventory_2_outlined,
                      color: low.isEmpty ? Colors.green : Colors.red),
                  title: Text(low.isEmpty
                      ? 'No product is low on stock'
                      : '${low.length} product(s) low on stock'),
                  subtitle: low.isEmpty
                      ? null
                      : Text(low.map((d) => s(d.data()['sku'])).join(', ')),
                  onTap: () => onOpen(3),
                ),
                if (noCost > 0)
                  ListTile(
                    leading: const Icon(Icons.info_outline, color: Colors.orange),
                    title: Text('$noCost product(s) have no cost price yet'),
                    subtitle: const Text('Add cost to see real profit'),
                    onTap: () => onOpen(3),
                  ),
              ]),
            );
          },
        ),
      ],
    );
  }
}
