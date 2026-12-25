import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../data.dart';
import '../../ims/files.dart';
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../photo.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'common.dart';

const _tabs = ['Action needed', 'At risk', 'Out of stock', 'All'];

/// What to buy and when, from the last 30 days of orders.
class PlanningPage extends StatefulWidget {
  const PlanningPage(this.d, {super.key});
  final ImsData d;

  @override
  State<PlanningPage> createState() => _PlanningPageState();
}

class _PlanningPageState extends State<PlanningPage> {
  String _tab = _tabs.first;
  late final Future<Map<String, num>> _sold = _load();

  Future<Map<String, num>> _load() async {
    final moves = await col('stockMoves')
        .where('at',
            isGreaterThanOrEqualTo: Timestamp.fromDate(
                DateTime.now().subtract(const Duration(days: 30))))
        .orderBy('at', descending: true)
        .limit(5000)
        .get();
    final sold = <String, num>{};
    for (final x in moves.docs) {
      final m = x.data();
      if (s(m['source']) != 'Order' || m['good'] == false) continue;
      sold[s(m['code'])] = (sold[s(m['code'])] ?? 0) - n(m['qty']);
    }
    return sold;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, num>>(
        future: _sold,
        builder: (context, snap) {
          if (snap.hasError) {
            return EmptyNote('Could not load sales:\n${snap.error}');
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = widget.d;
          final rows = [
            for (final m in d.items)
              if (m.active &&
                  (!m.isBundle || m.kit) &&
                  d.sellableOf(m) != null)
                (
                  m,
                  d.sellableOf(m)!,
                  planFor(d.sellableOf(m)!, snap.data![m.code] ?? 0, m.low,
                      m.leadDays)
                )
          ]..sort((a, b) =>
              (a.$3.daysLeft ?? 1 << 30).compareTo(b.$3.daysLeft ?? 1 << 30));
          int count(String t) => rows.where((r) => r.$3.status == t).length;
          final list = [
            for (final r in rows)
              if (_tab == 'All' || r.$3.status == _tab) r
          ];
          return Column(children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in _tabs)
                  ChoiceChip(
                    label: Text(
                        '$t (${t == 'All' ? rows.length : count(t)})'),
                    selected: _tab == t,
                    onSelected: (_) => setState(() => _tab = t),
                  ),
                OutlinedButton.icon(
                  onPressed: list.isEmpty
                      ? null
                      : () => giveSheet(
                              context, 'inventory-planning-${today()}.xlsx', [
                            [
                              'Master SKU', 'Name', 'Stock', 'Sold per day',
                              'Low stock alert', 'Days left', 'Status',
                              'Buy (30 days)'
                            ],
                            for (final (m, stock, p) in list)
                              [
                                m.code, m.name, stock,
                                double.parse(p.perDay.toStringAsFixed(1)),
                                m.low, p.daysLeft, p.status, p.restock
                              ],
                          ]),
                  icon: const Icon(Icons.download, size: 18),
                  label: const Text('Excel'),
                ),
              ]),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                  'From orders of the last 30 days. If a product has no lead '
                  'time, $defaultLeadDays days is used.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12)),
            ),
            Expanded(
              child: list.isEmpty
                  ? const EmptyNote('Nothing here.')
                  : ListView.builder(
                      padding: const EdgeInsets.only(top: 8, bottom: 40),
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final (m, stock, p) = list[i];
                        return RowCard(
                          leading: SkuPhoto(m.photo),
                          title: m.code,
                          subtitle: [
                            if (m.name.isNotEmpty) m.name,
                            p.status,
                          ].join(' · '),
                          right: [
                            Figure('Stock', qtyText(stock)),
                            Figure('Per day', p.perDay.toStringAsFixed(1)),
                            Figure('Days left', '${p.daysLeft ?? '–'}'),
                            Figure('Buy', '${p.restock}'),
                          ],
                        );
                      },
                    ),
            ),
          ]);
        },
      );
}
