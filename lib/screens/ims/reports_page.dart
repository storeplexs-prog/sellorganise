import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../data.dart';
import '../../ims/files.dart';
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'common.dart';
import 'logs_page.dart';

/// Reports: Excel downloads made from the live stock.
class ReportsPage extends StatelessWidget {
  const ReportsPage(this.d, {super.key});
  final ImsData d;

  List<List<Object?>> _bySku() => [
        [
          'Master SKU', 'Name', 'Category', 'Kind', 'Available', 'Blocked',
          'Good', 'Unsellable', 'Cost', 'Stock Value', 'Low Stock Alert',
          'Channel SKUs'
        ],
        for (final m in d.items)
          [
            m.code, m.name, m.category,
            m.isBundle ? (m.kit ? 'Packed kit' : 'Bundle') : 'Single',
            d.sellableOf(m), d.blocked[m.code] ?? 0, m.good, m.bad,
            costOf(m, d.all),
            costOf(m, d.all) == null ? null : costOf(m, d.all)! * m.good,
            m.low, d.linksOf[m.code]?.length ?? 0,
          ],
      ];

  List<List<Object?>> _byShelf() => [
        ['Shelf', 'Master SKU', 'Name', 'Good', 'Unsellable'],
        for (final sh in ({
          ...d.shelves,
          for (final m in d.items) ...m.inv.keys
        }.toList()
          ..sort()))
          for (final m in d.items)
            if (m.at(sh, true) != 0 || m.at(sh, false) != 0)
              [sh, m.code, m.name, m.at(sh, true), m.at(sh, false)],
      ];

  List<List<Object?>> _stockOut() => [
        ['Master SKU', 'Name', 'Available', 'Low Stock Alert', 'Status'],
        for (final m in d.items)
          if (d.isLow(m))
            [
              m.code, m.name, d.sellableOf(m), m.low,
              d.sellableOf(m)! <= 0 ? 'Out of stock' : 'Low stock'
            ],
      ];

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _moves(
          int days) async =>
      (await col('stockMoves')
              .where('at',
                  isGreaterThanOrEqualTo: Timestamp.fromDate(
                      DateTime.now().subtract(Duration(days: days))))
              .orderBy('at', descending: true)
              .limit(5000)
              .get())
          .docs;

  Future<List<List<Object?>>> _reorder() async {
    final sold = <String, num>{};
    for (final x in await _moves(30)) {
      final m = x.data();
      if (s(m['source']) != 'Order' || m['good'] == false) continue;
      sold[s(m['code'])] = (sold[s(m['code'])] ?? 0) - n(m['qty']);
    }
    return [
      ['Master SKU', 'Name', 'Available', 'Sold (30 days)', 'Buy'],
      for (final m in d.items)
        if (m.active && (!m.isBundle || m.kit) && d.sellableOf(m) != null)
          if (_buy(m, sold[m.code] ?? 0) > 0)
            [m.code, m.name, d.sellableOf(m), sold[m.code] ?? 0,
             _buy(m, sold[m.code] ?? 0)],
    ];
  }

  /// Enough for 30 more days, when stock is low or will not last that long.
  num _buy(Msku m, num sold) {
    final have = d.sellableOf(m)!;
    if (have > m.low && have >= sold) return 0;
    final want = sold > m.low * 2 ? sold : m.low * 2;
    return want > have ? want - have : 0;
  }

  Future<List<List<Object?>>> _movement() async {
    final inQ = <String, num>{}, outQ = <String, num>{};
    for (final x in await _moves(30)) {
      final m = x.data();
      final t = s(m['type']);
      if (m['good'] == false ||
          t == AdjType.shelfTransfer.label ||
          t == AdjType.stockTransfer.label) {
        continue;
      }
      final q = n(m['qty']);
      final to = q >= 0 ? inQ : outQ;
      to[s(m['code'])] = (to[s(m['code'])] ?? 0) + q.abs();
    }
    return [
      [
        'Master SKU', 'Name', 'In (30 days)', 'Out (30 days)',
        'Available', 'Days Left'
      ],
      for (final m in d.items)
        if (!m.isBundle || m.kit)
          [
            m.code, m.name, inQ[m.code] ?? 0, outQ[m.code] ?? 0,
            d.sellableOf(m),
            (outQ[m.code] ?? 0) == 0 || d.sellableOf(m) == null
                ? null
                : (d.sellableOf(m)! / (outQ[m.code]! / 30)).floor(),
          ],
    ];
  }

  /// Remembers the last 30 downloads for the list under the reports.
  Future<void> _record(String title) async {
    final doc = col('settings').doc('reportLog');
    final old = ((await doc.get()).data()?['list'] as List?) ?? const [];
    await doc.set({
      'list': [
        {'title': title, 'by': myName(), 'on': today()},
        ...old.take(29),
      ]
    });
  }

  @override
  Widget build(BuildContext context) {
    final reports = <(String, String, IconData, String,
        Future<List<List<Object?>>> Function())>[
      ('Inventory by SKU', 'Stock, cost and value of every master SKU',
          Icons.inventory_2_outlined, 'inventory-by-sku', () async => _bySku()),
      ('Inventory by Shelf', 'What is kept on each shelf',
          Icons.shelves, 'inventory-by-shelf', () async => _byShelf()),
      ('Stock Out Report', 'SKUs that are low or finished',
          Icons.trending_down, 'stock-out', () async => _stockOut()),
      ('Reorder List', 'What to buy now, from low stock and 30 days of orders',
          Icons.shopping_cart_outlined, 'reorder', _reorder),
      ('SKU Movement', 'Pieces in and out in 30 days, and days of stock left',
          Icons.swap_vert, 'sku-movement', _movement),
      ('Adjustment Log', 'Every stock change of the last 30 days',
          Icons.history, 'adjustment-log', () async => [
                logHeader,
                for (final x in await _moves(30)) logCells(x.data())
              ]),
    ];
    return ListView(padding: const EdgeInsets.all(16), children: [
      LayoutBuilder(builder: (_, box) {
        final n = box.maxWidth >= 700 ? 2 : 1;
        final w = (box.maxWidth - 12 * (n - 1)) / n;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final (title, text, icon, file, make) in reports)
            SizedBox(
              width: w,
              child: Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Icon(icon, color: AppColors.primary),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text(title,
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800))),
                        ]),
                        const SizedBox(height: 6),
                        Text(text, style: mutedSmall),
                        const SizedBox(height: 14),
                        BusyButton(
                          label: 'Download Excel',
                          icon: Icons.download,
                          outlined: true,
                          onPressed: () async {
                            final rows = await make();
                            if (!context.mounted) return;
                            if (rows.length < 2) {
                              toast(context, 'Nothing to show in this report');
                              return;
                            }
                            await giveSheet(
                                context, '$file-${today()}.xlsx', rows);
                            await _record(title);
                          },
                        ),
                      ]),
                ),
              ),
            ),
        ]);
      }),
      const SizedBox(height: 12),
      AppCard(
        title: 'Reports repository',
        subtitle: 'The last 30 reports downloaded here.',
        child: StreamBuilder(
          stream: col('settings').doc('reportLog').snapshots(),
          builder: (context, snap) {
            final list = (snap.data?.data()?['list'] as List?) ?? const [];
            if (list.isEmpty) return const Text('No report yet.');
            return Column(children: [
              for (final r in list.cast<Map>())
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${r['title']}'),
                  subtitle: Text('${r['on']} · ${r['by']}'),
                ),
            ]);
          },
        ),
      ),
    ]);
  }
}
