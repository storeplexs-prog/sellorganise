import 'package:flutter/material.dart';

import '../data.dart';
import '../panels.dart';
import '../ui.dart';
import '../widgets.dart';

/// Sales of one account or one marketplace.
class SalesSum {
  final _orders = <String>{};
  num money = 0, pieces = 0;
  int unpriced = 0;
  int get orders => _orders.length;

  void add(Map<String, dynamic> o) {
    final id = s(o['orderId']);
    _orders.add(id.isEmpty ? '#${_orders.length}' : id);
    money += n(o['amount']);
    pieces += n(o['qty']) <= 0 ? 1 : n(o['qty']);
    if (n(o['amount']) <= 0) unpriced++;
  }
}

/// The sales of the days [from]..[to] (yyyy-mm-dd): in total, by marketplace,
/// by account and by day. Cancelled orders are not sales.
class SalesReport {
  SalesReport(
      Iterable<Map<String, dynamic>> orders, String from, String to) {
    for (final o in oncePerLine(orders)) {
      final date = s(o['date']);
      if (date.length < 10 || s(o['status']) == 'Cancelled') continue;
      final day = date.substring(0, 10);
      if (day.compareTo(from) < 0 || day.compareTo(to) > 0) continue;
      final account = s(o['account']);
      final platform = panelFor(account).channel;
      total.add(o);
      (platforms[platform] ??= SalesSum()).add(o);
      ((accounts[platform] ??= {})[account] ??= SalesSum()).add(o);
      (days[day] ??= SalesSum()).add(o);
    }
  }

  final total = SalesSum();
  final platforms = <String, SalesSum>{};
  final accounts = <String, Map<String, SalesSum>>{};
  final days = <String, SalesSum>{};
}

const salesPeriods = ['Today', 'Yesterday', '7 days', '30 days'];

/// First and last day of a period.
(String, String) salesRange(String period, DateTime now) {
  String back(int d) => ymd(now.subtract(Duration(days: d)));
  return switch (period) {
    'Yesterday' => (back(1), back(1)),
    '7 days' => (back(6), back(0)),
    '30 days' => (back(29), back(0)),
    _ => (back(0), back(0)),
  };
}

/// Sales with a choice of period, split by marketplace.
class SalesPanel extends StatefulWidget {
  const SalesPanel(this.orders, {super.key});

  /// Order lines of at least the last 30 days.
  final List<Map<String, dynamic>> orders;

  @override
  State<SalesPanel> createState() => _SalesPanelState();
}

class _SalesPanelState extends State<SalesPanel> {
  var _period = 'Today';

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final (from, to) = salesRange(_period, now);
    final report = SalesReport(widget.orders, from, to);
    final total = report.total;
    final platforms = report.platforms.entries.toList()
      ..sort((a, b) => b.value.orders.compareTo(a.value.orders));
    // The last seven days, for the bars.
    final week = SalesReport(
        widget.orders, salesRange('7 days', now).$1, ymd(now)).days;
    final days = [
      for (var i = 6; i >= 0; i--) now.subtract(Duration(days: i))
    ];
    final top = days.fold<int>(1, (m, d) {
      final c = week[ymd(d)]?.orders ?? 0;
      return c > m ? c : m;
    });

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in salesPeriods)
          ChoiceChip(
              label: Text(p),
              selected: p == _period,
              onSelected: (_) => setState(() => _period = p)),
      ]),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            gradient: AppColors.night,
            borderRadius: BorderRadius.circular(22)),
        child: Column(children: [
          Text('Sales, ${_period.toLowerCase()}',
              style: const TextStyle(color: Color(0xFFC9CAE8))),
          Text(rs(total.money),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w800)),
          Text(
              '${total.orders} orders · '
              '${total.pieces.toStringAsFixed(0)} pieces',
              style: const TextStyle(color: Color(0xFFC9CAE8))),
          if (total.unpriced > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  '${total.unpriced} order lines have no amount yet, '
                  'so they are not in the rupees.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Color(0xFFFFD58A), fontSize: 11.5)),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      AppCard(
        title: 'Platform wise',
        child: Column(children: [
          if (platforms.isEmpty)
            const Padding(
                padding: EdgeInsets.all(14),
                child: Text('No sales in this period.')),
          for (final p in platforms) ..._platform(p.key, p.value, report),
        ]),
      ),
      const SizedBox(height: 12),
      AppCard(
        title: 'Orders, last 7 days',
        child: SizedBox(
          height: 130,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final d in days)
              Expanded(
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text('${week[ymd(d)]?.orders ?? 0}',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Container(
                        height: 80 * (week[ymd(d)]?.orders ?? 0) / top + 2,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(6)),
                      ),
                      const SizedBox(height: 4),
                      Text('${d.day}/${d.month}',
                          style: const TextStyle(
                              fontSize: 10.5, color: AppColors.muted)),
                    ]),
              ),
          ]),
        ),
      ),
    ]);
  }

  List<Widget> _platform(String name, SalesSum sum, SalesReport report) {
    final color = channelColor(name);
    final share =
        report.total.orders == 0 ? 0.0 : sum.orders / report.total.orders;
    final mine = report.accounts[name]!.entries.toList()
      ..sort((a, b) => b.value.orders.compareTo(a.value.orders));
    return [
      Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Row(children: [
          CircleAvatar(
              radius: 17,
              backgroundColor: color,
              child: Text(channelShort(name),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800))),
          const SizedBox(width: 10),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 5),
              LinearProgressIndicator(
                  value: share,
                  minHeight: 6,
                  color: color,
                  backgroundColor: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6)),
            ]),
          ),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(rs(sum.money),
                style: const TextStyle(fontWeight: FontWeight.w800)),
            Text('${sum.orders} orders',
                style:
                    const TextStyle(fontSize: 11.5, color: AppColors.muted)),
          ]),
        ]),
      ),
      for (final a in mine)
        Padding(
          padding: const EdgeInsets.fromLTRB(44, 2, 0, 2),
          child: Row(children: [
            Expanded(
                child: Text(a.key, style: const TextStyle(fontSize: 12.5))),
            Text('${a.value.orders} orders · ${rs(a.value.money)}',
                style: const TextStyle(fontSize: 12.5)),
          ]),
        ),
    ];
  }
}

/// The phone app's sales dashboard.
class SalesPage extends StatelessWidget {
  const SalesPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sales dashboard')),
        body: QueryList(
          query: col('orders').where('date',
              isGreaterThanOrEqualTo: salesRange('30 days', DateTime.now()).$1),
          builder: (context, docs) => ListView(
              padding: const EdgeInsets.all(14),
              children: [SalesPanel([for (final d in docs) d.data()])]),
        ),
      );
}

/// Today's sales on the phone's first screen.
class SalesBanner extends StatelessWidget {
  const SalesBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final today = ymd(DateTime.now());
    return SizedBox(
      height: 84,
      child: QueryList(
        query: col('orders').where('date', isGreaterThanOrEqualTo: today),
        builder: (context, docs) {
          final total =
              SalesReport([for (final d in docs) d.data()], today, today).total;
          return Card(
            child: ListTile(
              leading: const Icon(Icons.bar_chart_rounded,
                  size: 32, color: AppColors.primary),
              title: Text('Today: ${rs(total.money)}',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              subtitle: Text('${total.orders} orders · Sales dashboard'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const SalesPage())),
            ),
          );
        },
      ),
    );
  }
}
