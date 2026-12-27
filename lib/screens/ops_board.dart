import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';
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

/// A new order the marketplace does not let you pack yet. Flipkart says from
/// when; without that, one due after tomorrow is waiting too.
bool isUpcoming(Map<String, dynamic> o, DateTime now) {
  if (stageOf(o) != 'New') return false;
  final after = s(o['dispatchAfter']);
  if (after.isNotEmpty) {
    String two(int v) => '$v'.padLeft(2, '0');
    final at = '${ymd(now)} ${two(now.hour)}:${two(now.minute)}';
    return after.compareTo(at) > 0;
  }
  final by = s(o['shipBy']);
  return by.length >= 10 &&
      by.substring(0, 10).compareTo(ymd(now.add(const Duration(days: 1)))) > 0;
}

/// Amount of orders dated [day].
(int, num) dayTotals(Iterable<Map<String, dynamic>> orders, String day) {
  final mine = oncePerLine(orders.where(
      (o) => s(o['date']) == day && s(o['status']) != 'Cancelled'));
  return (
    orderCount(mine),
    mine.fold<num>(0, (a, o) => a + n(o['amount']))
  );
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
    final lines = oncePerLine(orders);
    final waiting = <String, int>{
      for (final st in stages)
        st: orderCount(lines.where(
            (o) => stageOf(o) == st && !isUpcoming(o, DateTime.now())))
    };
    final recent = lines.where((o) =>
        s(o['date']).compareTo(from) >= 0 && s(o['status']) != 'Cancelled');
    final byAccount = <String, num>{
      for (final a in {for (final o in recent) s(o['account'])})
        a: orderCount(recent.where((o) => s(o['account']) == a))
    };
    final rows = byAccount.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Appear(order: 0, child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth >= 600 ? (box.maxWidth - 12) / 2 : box.maxWidth;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          SizedBox(
              width: w,
              child: _Today('Today\'s revenue', Icons.currency_rupee,
                  AppColors.green, t.$2, y.$2, rs)),
          SizedBox(
              width: w,
              child: _Today('Today\'s orders', Icons.shopping_bag_outlined,
                  AppColors.primary, t.$1, y.$1, (v) => v.toStringAsFixed(0))),
        ]);
      })),
      const SizedBox(height: 12),
      Appear(order: 2, child: AppCard(
        title: 'Fulfilment',
        subtitle: 'Tap a stage to work on it',
        child: Row(children: [
          for (final (i, st) in stages.take(4).indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: _Stage(st, waiting[st] ?? 0, () {
                Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => ProcessScreen(initial: i)));
              }),
            ),
          ],
        ]),
      )),
      const SizedBox(height: 12),
      Appear(order: 4, child: AppCard(
        title: 'Orders',
        subtitle: 'Last 7 days',
        child: _Week([
          for (var i = 6; i >= 0; i--)
            (
              '${now.subtract(Duration(days: i)).day}',
              dayTotals(orders, ymd(now.subtract(Duration(days: i)))).$1
            )
        ]),
      )),
      if (rows.isNotEmpty) ...[
        const SizedBox(height: 12),
        Appear(order: 6, child: AppCard(
          title: 'Orders by channel',
          subtitle: 'Last 7 days',
          child: BarList(rows: [
            for (final e in rows) (e.key, e.value, channelColor(e.key))
          ]),
        )),
      ],
    ]);
  }
}

/// A number that counts up when it appears.
class _Today extends StatelessWidget {
  const _Today(
      this.label, this.icon, this.color, this.value, this.before, this.format);
  final String label;
  final IconData icon;
  final Color color;
  final num value, before;
  final String Function(num) format;

  @override
  Widget build(BuildContext context) {
    final up = value >= before;
    final trend = up ? AppColors.green : AppColors.red;
    return HoverLift(
      child: AppCard(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label.toUpperCase(),
                  style: const TextStyle(
                      fontSize: 11,
                      letterSpacing: 0.8,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted)),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: value.toDouble()),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => Text(format(v.round()),
                    style: const TextStyle(
                        fontSize: 26, fontWeight: FontWeight.w800)),
              ),
              Row(children: [
                Icon(up ? Icons.arrow_upward : Icons.arrow_downward,
                    size: 13, color: trend),
                const SizedBox(width: 3),
                Flexible(
                  child: Text('Yesterday ${format(before)}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.muted)),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Upright bars, one per day.
class _Week extends StatelessWidget {
  const _Week(this.days);
  final List<(String, num)> days;

  @override
  Widget build(BuildContext context) {
    final top = days.fold<num>(1, (a, d) => d.$2 > a ? d.$2 : a);
    return SizedBox(
      height: 150,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final (label, v) in days)
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              Text(v.toStringAsFixed(0),
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: (v / top).toDouble()),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (_, h, __) => Container(
                  height: 4 + 100 * h,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                      gradient: AppColors.brand,
                      borderRadius: BorderRadius.circular(4)),
                ),
              ),
              const SizedBox(height: 6),
              Text(label,
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.muted)),
            ]),
          ),
      ]),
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
          child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
              border: Border(
                  top: BorderSide(
                      width: 3,
                      color:
                          count > 0 ? AppColors.primary : AppColors.border))),
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$count',
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: count > 0 ? AppColors.text : AppColors.muted)),
            Text(label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted)),
          ]),
        ),
      ));
}
