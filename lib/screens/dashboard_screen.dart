import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../auto.dart';
import '../data.dart';
import '../ims/logic.dart';
import '../ui.dart';
import '../widgets.dart';
import 'invi_extras.dart';
import 'ops_board.dart';
import 'sales_page.dart';
import '../team.dart';
import 'connection_warning.dart';
import 'sync_button.dart';

/// (orders, revenue) per SKU for orders of the last [days] days, best first.
List<(String, int, num)> topSkus(
    Iterable<Map<String, dynamic>> orders, int days, DateTime now) {
  final from = ymd(now.subtract(Duration(days: days - 1)));
  final of = <String, List<Map<String, dynamic>>>{};
  final money = <String, num>{};
  for (final o in oncePerLine(orders)) {
    final sku = s(o['sku']);
    if (sku.isEmpty ||
        s(o['status']) == 'Cancelled' ||
        s(o['date']).compareTo(from) < 0) {
      continue;
    }
    (of[sku] ??= []).add(o);
    money[sku] = (money[sku] ?? 0) + n(o['amount']);
  }
  return [for (final k in of.keys) (k, orderCount(of[k]!), money[k]!)]
    ..sort((a, b) => b.$2 != a.$2 ? b.$2 - a.$2 : b.$3.compareTo(a.$3));
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.onOpen});
  final ValueChanged<String> onOpen;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _docs = <String, List<Doc>>{};
  final _subs = <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
  String _tab = 'Top performing';
  int _days = 7;

  @override
  void initState() {
    super.initState();
    for (final name in ['orders', 'masterSkus']) {
      _subs.add(col(name).snapshots().listen(
          (snap) => setState(() => _docs[name] = snap.docs),
          onError: (Object e) {
        if (mounted) toast(context, 'Could not load $name: $e');
      }));
    }
  }

  @override
  void dispose() {
    for (final x in _subs) {
      x.cancel();
    }
    super.dispose();
  }

  Widget _chips<T>(List<T> values, T value, String Function(T) label,
          ValueChanged<T> pick) =>
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final v in values)
          ChoiceChip(
              label: Text(label(v)),
              selected: v == value,
              onSelected: (_) => setState(() => pick(v))),
      ]);

  @override
  Widget build(BuildContext context) {
    if (_docs.length < 2) {
      return const Center(child: CircularProgressIndicator());
    }
    // Half-empty leftovers are not orders; every other page skips them too.
    final orders = [
      for (final d in _docs['orders']!)
        if (!isGhost(d.data())) d.data()
    ];
    final all = <String, Msku>{
      for (final d in _docs['masterSkus']!) d.id: Msku.fromMap(d.id, d.data())
    };
    final stock = [
      for (final m in all.values)
        if (m.active) (m, sellable(m, all, const <String, num>{}))
    ];
    final out = [for (final x in stock) if (x.$2 != null && x.$2! <= 0) x];
    final low = [
      for (final x in stock)
        if (x.$2 != null && x.$2! > 0 && x.$2! <= x.$1.low) x
    ];
    final rows = switch (_tab) {
      'Top performing' => [
          for (final (sku, count, money) in topSkus(orders, _days, DateTime.now())
              .take(10))
            (sku, '$count order${count == 1 ? '' : 's'}', rs(money))
        ],
      _ => [
          for (final (m, have) in _tab == 'Out of stock' ? out : low)
            (m.code, m.name, '$have left')
        ],
    };

    return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 40), children: [
      if (seesOrders) const ConnectionWarning(),
      if (canSee('Orders'))
        const Align(alignment: Alignment.centerRight, child: SyncNowButton()),
      ValueListenableBuilder<List<String>>(
        valueListenable: stockProblems,
        builder: (context, bad, _) => bad.isEmpty
            ? const SizedBox()
            : AppCard(
                title: 'Stock not updated',
                child: Column(children: [
                  for (final b in bad.take(5))
                    AttentionRow(
                        icon: Icons.link_off,
                        color: AppColors.amber,
                        title: b,
                        text: 'Link this SKU',
                        onTap: () => widget.onOpen('Link Channel SKUs')),
                ]),
              ),
      ),
      Appear(child: OpsBoard(orders: orders)),
      const SizedBox(height: 12),
      SalesPanel(orders),
      const SizedBox(height: 12),
      ValueListenableBuilder<List<String>>(
        valueListenable: stockProblems,
        builder: (context, bad, _) => Appear(
            order: 1,
            child: TodayPanel(
                orders: orders, failed: bad.length, onOpen: widget.onOpen)),
      ),
      const SizedBox(height: 12),
      Appear(
        order: 2,
        child: AppCard(
          title: 'Products',
          subtitle: 'Out of stock ${out.length} · Low stock ${low.length}',
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _chips(['Top performing', 'Out of stock', 'Low stock'], _tab,
                    (v) => v, (v) => _tab = v),
                if (_tab == 'Top performing') ...[
                  const SizedBox(height: 8),
                  _chips([7, 14, 30], _days, (v) => '$v days', (v) => _days = v),
                ],
                const SizedBox(height: 8),
                if (rows.isEmpty)
                  const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Nothing to show.')),
                for (final (i, r) in rows.take(20).indexed)
                  ListTile(
                    dense: true,
                    leading: Text('${i + 1}'),
                    title: Text(r.$1,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(r.$2),
                    trailing: Text(r.$3,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
              ]),
        ),
      ),
    ]);
  }
}
