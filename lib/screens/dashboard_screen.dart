import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/logic.dart';
import '../ui.dart';
import '../widgets.dart';
import 'tasks_screen.dart' show taskDone;
import '../auto.dart';
import 'ops_board.dart';

/// "Today": hero summary, attention list, channels, plan and sales.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.onOpen});

  /// Opens a tab: 1 Plan, 2 Money, 3 Orders, 6 IMS.
  final ValueChanged<int> onOpen;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _data = <String, List<Doc>>{};
  final _subs = <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];

  @override
  void initState() {
    super.initState();
    for (final name in ['tasks', 'orders', 'masterSkus', 'pnl', 'accounts']) {
      _subs.add(col(name).snapshots().listen(
            (snap) => setState(() => _data[name] = snap.docs),
            onError: (Object e) => debugPrint('$name: $e'),
          ));
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  List<Doc> _get(String n) => _data[n] ?? const [];

  @override
  Widget build(BuildContext context) {
    if (_data.length < 5) {
      return const Center(child: CircularProgressIndicator());
    }
    final open = widget.onOpen;
    final t0 = today();

    // Tasks
    final todayTasks = <Doc>[];
    var overdue = 0;
    for (final d in _get('tasks')) {
      final t = d.data();
      final date = s(t['date']);
      final done = taskDone(t, t0);
      if (t['daily'] == true || date == t0) todayTasks.add(d);
      if (t['daily'] != true && date.isNotEmpty && date.compareTo(t0) < 0 && !done) {
        overdue++;
      }
    }
    todayTasks.sort((a, b) {
      final da = taskDone(a.data(), t0) ? 1 : 0;
      final db2 = taskDone(b.data(), t0) ? 1 : 0;
      if (da != db2) return da - db2;
      return priorities
          .indexOf(s(a.data()['priority']))
          .compareTo(priorities.indexOf(s(b.data()['priority'])));
    });
    final todayOpen = todayTasks.where((d) => !taskDone(d.data(), t0)).length;

    // Orders
    final counts = <String, int>{};
    final ordersByAcc = <String, int>{};
    for (final d in _get('orders')) {
      final st = s(d.data()['status']);
      counts[st] = (counts[st] ?? 0) + 1;
      final a = s(d.data()['account']);
      ordersByAcc[a] = (ordersByAcc[a] ?? 0) + 1;
    }
    final toDispatch = (counts['Pending'] ?? 0) + (counts['Ready to ship'] ?? 0);
    final returns = (counts['RTO'] ?? 0) + (counts['Customer return'] ?? 0);
    final finished = returns + (counts['Delivered'] ?? 0);
    final returnRate = finished == 0 ? 0.0 : returns / finished * 100;

    // Stock
    final all = <String, Msku>{};
    for (final d in _get('masterSkus')) {
      final m = Msku.fromMap(d.id, d.data());
      all[m.code] = m;
    }
    final products = all.values.where((m) => m.active).toList();
    final low = products.where((m) {
      final can = sellable(m, all, const <String, num>{});
      return can != null && can <= m.low;
    }).toList();
    final noCost = products.where((m) => costOf(m, all) == null).length;

    // Money
    num sales = 0, profit = 0;
    final salesByAcc = <String, num>{};
    final profitByAcc = <String, num>{};
    for (final d in _get('pnl')) {
      final e = d.data();
      final a = s(e['account']);
      sales += n(e['sales']);
      profit += profitOf(e);
      salesByAcc[a] = (salesByAcc[a] ?? 0) + n(e['sales']);
      profitByAcc[a] = (profitByAcc[a] ?? 0) + profitOf(e);
    }
    final accounts = _get('accounts').map((d) => s(d.data()['name'])).toList();

    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final wide = w >= 900;
      final pad = wide ? 28.0 : 14.0;
      const gap = 16.0;
      final inner = (w - pad * 2).clamp(0, 1280).toDouble();

      Widget twoCols(Widget a, Widget b, {int fa = 1, int fb = 1}) => wide
          ? IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(flex: fa, child: a),
                const SizedBox(width: gap),
                Expanded(flex: fb, child: b),
              ]),
            )
          : Column(children: [a, const SizedBox(height: gap), b]);

      // Needs attention
      final attention = <Widget>[
        if (toDispatch > 0)
          AttentionRow(
              icon: Icons.local_shipping_outlined,
              color: AppColors.amber,
              title: '$toDispatch order${toDispatch == 1 ? '' : 's'} to dispatch',
              text: 'Pack and hand over before courier pickup',
              onTap: () => open(3)),
        if (overdue > 0)
          AttentionRow(
              icon: Icons.history_toggle_off,
              color: AppColors.red,
              title: '$overdue task${overdue == 1 ? '' : 's'} overdue',
              text: 'Finish or move them to a new date',
              onTap: () => open(1)),
        if (low.isNotEmpty)
          AttentionRow(
              icon: Icons.inventory_2_outlined,
              color: AppColors.red,
              title: '${low.length} SKU${low.length == 1 ? '' : 's'} low on stock',
              text: low.take(3).map((m) => m.code).join(', '),
              onTap: () => open(6)),
        if (noCost > 0)
          AttentionRow(
              icon: Icons.price_change_outlined,
              color: AppColors.blue,
              title: 'Cost price missing for $noCost SKU${noCost == 1 ? '' : 's'}',
              text: 'Add it to see real profit per piece',
              onTap: () => open(6)),
        if (returnRate >= 20)
          AttentionRow(
              icon: Icons.assignment_return_outlined,
              color: AppColors.violet,
              title: 'High returns: ${returnRate.toStringAsFixed(0)}%',
              text: 'Check listing photos, size and packing',
              onTap: () => open(3)),
      ];

      // Channel tiles
      final channelW = wide
          ? (inner - gap * 3) / 4
          : (inner - gap) / 2;
      final channels = Wrap(spacing: gap, runSpacing: gap, children: [
        for (final a in accounts)
          SizedBox(
            width: channelW,
            child: _ChannelCard(
              account: a,
              orders: ordersByAcc[a] ?? 0,
              sales: salesByAcc[a] ?? 0,
              profit: profitByAcc[a],
              onTap: () => open(2),
            ),
          ),
      ]);

      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(pad, wide ? 8 : 12, pad, 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1280),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Appear(
                    child: _Hero(
                  toDispatch: toDispatch,
                  todayOpen: todayOpen,
                  sales: sales,
                  profit: profit,
                  returnRate: returnRate,
                  onOpen: open,
                  wide: wide,
                )),
                const SizedBox(height: gap),
                Appear(
                    order: 1,
                    child: OpsBoard(
                        orders: [for (final d in _get('orders')) d.data()])),
                const SizedBox(height: gap),
                Appear(order: 2, child: twoCols(
                  AppCard(
                    title: 'Needs attention',
                    subtitle: attention.isEmpty
                        ? 'Nothing urgent'
                        : '${attention.length} thing${attention.length == 1 ? '' : 's'} to look at',
                    child: ValueListenableBuilder<List<String>>(
                      valueListenable: stockProblems,
                      builder: (context, bad, _) => Column(children: [
                        if (bad.isNotEmpty)
                          AttentionRow(
                              icon: Icons.link_off,
                              color: AppColors.red,
                              title: 'Stock not updated for ${bad.length} order${bad.length == 1 ? '' : 's'}',
                              text: bad.take(3).join('\n'),
                              onTap: () => open(6)),
                        attention.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 18),
                            child: Row(children: [
                              Icon(Icons.verified_outlined,
                                  color: AppColors.green),
                              SizedBox(width: 10),
                              Text('All clear. Good work!'),
                            ]),
                          )
                        : Column(children: attention),
                      ]),
                    ),
                  ),
                  AppCard(
                    title: 'Returns health',
                    subtitle: 'Customer returns + RTO vs delivered',
                    child: Column(children: [
                      const SizedBox(height: 8),
                      Gauge(
                        percent: returnRate,
                        label: 'return rate',
                        color: returnRate >= 20
                            ? AppColors.red
                            : returnRate >= 10
                                ? AppColors.amber
                                : AppColors.green,
                      ),
                      const SizedBox(height: 12),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                        _MiniFigure('Delivered', '${counts['Delivered'] ?? 0}'),
                        _MiniFigure('Returns', '${counts['Customer return'] ?? 0}'),
                        _MiniFigure('RTO', '${counts['RTO'] ?? 0}'),
                      ]),
                    ]),
                  ),
                  fa: 3,
                  fb: 2,
                )),
                const SizedBox(height: 26),
                const _SectionTitle('Channels', 'Orders and results for every seller account'),
                const SizedBox(height: 10),
                Appear(order: 4, child: channels),
                const SizedBox(height: 26),
                twoCols(
                  AppCard(
                    title: "Today's plan",
                    subtitle: '$todayOpen open · ${todayTasks.length - todayOpen} done',
                    trailing: TextButton(
                        onPressed: () => open(1), child: const Text('Open plan')),
                    child: todayTasks.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Text('No tasks for today.',
                                style: TextStyle(color: AppColors.muted)),
                          )
                        : Column(children: [
                            for (final d in todayTasks.take(7))
                              _PlanRow(doc: d, day: t0),
                          ]),
                  ),
                  AppCard(
                    title: 'Sales by account',
                    subtitle: 'From your sales entries',
                    trailing: TextButton(
                        onPressed: () => open(2), child: const Text('Open money')),
                    child: salesByAcc.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Text('No sales entries yet.',
                                style: TextStyle(color: AppColors.muted)),
                          )
                        : BarList(
                            format: (v) => rs(v),
                            rows: [
                              for (final e in (salesByAcc.entries.toList()
                                ..sort((a, b) => b.value.compareTo(a.value))))
                                (e.key, e.value, channelColor(e.key)),
                            ],
                          ),
                  ),
                  fa: 3,
                  fb: 2,
                ),
                const SizedBox(height: 26),
                const _SectionTitle('Stock', 'From your IMS master SKUs'),
                const SizedBox(height: 10),
                Wrap(spacing: gap, runSpacing: gap, children: [
                  StatCard(
                      width: wide ? (inner - gap * 3) / 4 : (inner - gap) / 2,
                      label: 'Master SKUs',
                      value: '${products.length}',
                      icon: Icons.inventory_2_outlined,
                      color: AppColors.primary,
                      onTap: () => open(6)),
                  StatCard(
                      width: wide ? (inner - gap * 3) / 4 : (inner - gap) / 2,
                      label: 'Low stock',
                      value: '${low.length}',
                      icon: Icons.trending_down,
                      color: low.isEmpty ? AppColors.green : AppColors.red,
                      onTap: () => open(6)),
                  StatCard(
                      width: wide ? (inner - gap * 3) / 4 : (inner - gap) / 2,
                      label: 'No cost price',
                      value: '$noCost',
                      icon: Icons.price_change_outlined,
                      color: noCost == 0 ? AppColors.green : AppColors.blue,
                      onTap: () => open(6)),
                  StatCard(
                      width: wide ? (inner - gap * 3) / 4 : (inner - gap) / 2,
                      label: 'Cancelled orders',
                      value: '${counts['Cancelled'] ?? 0}',
                      icon: Icons.block,
                      color: AppColors.muted,
                      onTap: () => open(3)),
                ]),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.toDispatch,
    required this.todayOpen,
    required this.sales,
    required this.profit,
    required this.returnRate,
    required this.onOpen,
    required this.wide,
  });
  final int toDispatch;
  final int todayOpen;
  final num sales;
  final num profit;
  final double returnRate;
  final ValueChanged<int> onOpen;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final name = nameFromEmail(FirebaseAuth.instance.currentUser?.email);
    final figures = Wrap(spacing: 28, runSpacing: 14, children: [
      _HeroFigure('Sales', rs(sales)),
      _HeroFigure(profit >= 0 ? 'Profit' : 'Loss', rs(profit),
          color: profit >= 0 ? const Color(0xFF6EE7B7) : const Color(0xFFFDA4AF)),
      _HeroFigure('Return rate', '${returnRate.toStringAsFixed(0)}%'),
    ]);
    final actions = Wrap(spacing: 8, runSpacing: 8, children: [
      ActionPill(
          dark: true,
          icon: Icons.local_shipping_outlined,
          label: 'Dispatch',
          onTap: () => onOpen(3)),
      ActionPill(
          dark: true,
          icon: Icons.event_note_outlined,
          label: 'Plan',
          onTap: () => onOpen(1)),
      ActionPill(
          dark: true,
          icon: Icons.inventory_2_outlined,
          label: 'Stock',
          onTap: () => onOpen(6)),
      ActionPill(
          dark: true,
          icon: Icons.account_balance_wallet_outlined,
          label: 'Money',
          onTap: () => onOpen(2)),
    ]);

    return Container(
      padding: EdgeInsets.all(wide ? 26 : 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: AppColors.night,
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${greeting()}, $name',
              style: const TextStyle(
                  color: Colors.white70, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
            toDispatch == 0 && todayOpen == 0
                ? 'You are all caught up today.'
                : '$toDispatch to dispatch · $todayOpen task${todayOpen == 1 ? '' : 's'} today',
            style: TextStyle(
                color: Colors.white,
                fontSize: wide ? 28 : 22,
                fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(dayFmt.format(DateTime.now()),
              style: const TextStyle(color: Colors.white54)),
          const SizedBox(height: 20),
          if (wide)
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: figures),
              actions,
            ])
          else ...[
            figures,
            const SizedBox(height: 16),
            actions,
          ],
        ],
      ),
    );
  }
}

class _HeroFigure extends StatelessWidget {
  const _HeroFigure(this.label, this.value, {this.color = Colors.white});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(color: Colors.white54, fontSize: 12)),
      const SizedBox(height: 2),
      Text(value,
          style: TextStyle(
              color: color, fontSize: 20, fontWeight: FontWeight.w800)),
    ]);
  }
}

class _MiniFigure extends StatelessWidget {
  const _MiniFigure(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Text(value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
    ]);
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, this.subtitle);
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Text(title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(width: 10),
      Expanded(
        child: Text(subtitle,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
      ),
    ]);
  }
}

class _ChannelCard extends StatelessWidget {
  const _ChannelCard(
      {required this.account,
      required this.orders,
      required this.sales,
      required this.profit,
      required this.onTap});
  final String account;
  final int orders;
  final num sales;
  final num? profit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = channelColor(account);
    final p = profit;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(channelShort(account),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(account,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 13)),
                ),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Sales',
                          style: TextStyle(fontSize: 11, color: AppColors.muted)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(rs(sales),
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text('Orders',
                        style: TextStyle(fontSize: 11, color: AppColors.muted)),
                    Text('$orders',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ],
                ),
              ]),
              if (p != null) ...[
                const SizedBox(height: 8),
                Text('${p >= 0 ? 'Profit' : 'Loss'} ${rs(p)}',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p >= 0 ? AppColors.green : AppColors.red)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.doc, required this.day});
  final Doc doc;
  final String day;

  @override
  Widget build(BuildContext context) {
    final t = doc.data();
    final done = taskDone(t, day);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Checkbox(
          value: done,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          onChanged: (v) async {
            if (t['daily'] == true) {
              await doc.reference.update({
                'doneDates': v == true
                    ? FieldValue.arrayUnion([day])
                    : FieldValue.arrayRemove([day])
              });
            } else {
              await doc.reference.update({'status': v == true ? 'Done' : 'To do'});
            }
          },
        ),
        Container(
          width: 8,
          height: 8,
          margin: const EdgeInsets.only(right: 10),
          decoration: BoxDecoration(
              color: channelColor(s(t['account'])), shape: BoxShape.circle),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s(t['title']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      decoration: done ? TextDecoration.lineThrough : null,
                      color: done ? AppColors.muted : AppColors.text)),
              Text(s(t['account']),
                  style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
            ],
          ),
        ),
        Pill(s(t['priority']), priorityColor(s(t['priority']))),
      ]),
    );
  }
}
