import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';
import '../widgets.dart';
import 'process_screen.dart';

/// Order stages from new to handed over.
const stages = ['New', 'Picked', 'Ready to ship', 'Manifest', 'Dispatched'];

/// The stage an order is in, or null when it is not on the way out.
String? stageOf(Map<String, dynamic> o) {
  switch (s(o['status'])) {
    case 'Pending':
      return o['picked'] == true ? 'Picked' : 'New';
    case 'Ready to ship':
      return s(o['manifest']).isEmpty ? 'Ready to ship' : 'Manifest';
    case 'Shipped':
      return 'Dispatched';
  }
  return null;
}

/// Amount of orders dated [day].
(int, num) dayTotals(Iterable<Map<String, dynamic>> orders, String day) {
  var count = 0;
  num amount = 0;
  for (final o in orders) {
    if (s(o['date']) != day || s(o['status']) == 'Cancelled') continue;
    count++;
    amount += n(o['amount']);
  }
  return (count, amount);
}

/// Today against yesterday, orders waiting at each stage, last 7 days by account.
class OpsBoard extends StatelessWidget {
  const OpsBoard({super.key, required this.orders});
  final List<Map<String, dynamic>> orders;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final t = dayTotals(orders, today());
    final y = dayTotals(orders, ymd(now.subtract(const Duration(days: 1))));
    final from = ymd(now.subtract(const Duration(days: 6)));
    final byAccount = <String, num>{};
    final waiting = <String, int>{};
    for (final o in orders) {
      final st = stageOf(o);
      if (st != null) waiting[st] = (waiting[st] ?? 0) + 1;
      if (s(o['date']).compareTo(from) >= 0 && s(o['status']) != 'Cancelled') {
        byAccount[s(o['account'])] = (byAccount[s(o['account'])] ?? 0) + 1;
      }
    }
    final rows = byAccount.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth >= 600 ? (box.maxWidth - 12) / 2 : box.maxWidth;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          SizedBox(width: w, child: _Today('Today\'s revenue', t.$2, y.$2, rs)),
          SizedBox(
              width: w,
              child: _Today('Today\'s orders', t.$1, y.$1,
                  (v) => v.toStringAsFixed(0))),
        ]);
      }),
      const SizedBox(height: 12),
      AppCard(
        title: 'Fulfilment',
        subtitle: 'Tap a stage to work on it',
        child: Wrap(spacing: 10, runSpacing: 10, children: [
          for (final (i, st) in stages.take(4).indexed)
            _Stage(st, waiting[st] ?? 0, () {
              Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => ProcessScreen(initial: i)));
            }),
        ]),
      ),
      if (rows.isNotEmpty) ...[
        const SizedBox(height: 12),
        AppCard(
          title: 'Orders by channel',
          subtitle: 'Last 7 days',
          child: BarList(rows: [
            for (final e in rows) (e.key, e.value, channelColor(e.key))
          ]),
        ),
      ],
    ]);
  }
}

/// A number that counts up when it appears.
class _Today extends StatelessWidget {
  const _Today(this.label, this.value, this.before, this.format);
  final String label;
  final num value, before;
  final String Function(num) format;

  @override
  Widget build(BuildContext context) {
    final up = value >= before;
    return HoverLift(
      child: AppCard(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: AppColors.muted)),
          Row(children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: value.toDouble()),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, v, __) => Text(format(v.round()),
                  style: const TextStyle(
                      fontSize: 28, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 8),
            Icon(up ? Icons.trending_up : Icons.trending_down,
                color: up ? AppColors.green : AppColors.red),
          ]),
          Text('Yesterday ${format(before)}',
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
    );
  }
}

class _Stage extends StatelessWidget {
  const _Stage(this.label, this.count, this.onTap);
  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => HoverLift(
        child: Material(
          color: count > 0 ? AppColors.mint : AppColors.bg,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: SizedBox(
              width: 132,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(children: [
                  Text('$count',
                      style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: count > 0 ? AppColors.primary : AppColors.muted)),
                  Text(label,
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        ),
      );
}
