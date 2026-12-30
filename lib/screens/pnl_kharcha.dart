import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../expense_logic.dart';
import '../team.dart';
import '../ui.dart';
import '../widgets.dart';
import 'ims/common.dart';

/// One month's profit after the kharcha of Purchases & Expenses.
class PnlKharcha extends StatefulWidget {
  const PnlKharcha({super.key, required this.sales});

  /// Every sales entry.
  final List<Map<String, dynamic>> sales;

  @override
  State<PnlKharcha> createState() => _PnlKharchaState();
}

class _PnlKharchaState extends State<PnlKharcha> {
  String _month = today().substring(0, 7);

  @override
  Widget build(BuildContext context) => QueryList(
        query: col('purchases'),
        builder: (context, bought) => StreamBuilder(
          stream: col('settings').doc('expenses').snapshots(),
          builder: (context, setting) {
            final credit = setting.data?.data()?['gstCredit'] == true;
            final entries = [for (final d in bought) d.data()];
            final months = {
              today().substring(0, 7),
              for (final e in entries)
                if (s(e['date']).length >= 7) s(e['date']).substring(0, 7)
            }.toList()
              ..sort((a, b) => b.compareTo(a));
            final sold = [
              for (final x in widget.sales)
                if (monthOfPeriod(s(x['period'])) == _month) x
            ];
            bool has(String k) => sold.any((x) => n(x[k]) != 0);
            final k = kharchaForPnl(entries, _month, gstCredit: credit, inSales: {
              if (has('ads')) 'Ads',
              if (has('shipping')) 'Courier',
              if (has('packing')) packagingType,
            });
            final profit = sold.fold<num>(0, (a, x) => a + profitOf(x));
            Widget line(String label, num v, {bool bold = false}) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    Expanded(child: Text(label)),
                    Text(rs(v),
                        style: TextStyle(
                            fontWeight:
                                bold ? FontWeight.w800 : FontWeight.w500)),
                  ]),
                );
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Drop<String>(
                          width: 200,
                          label: 'Month',
                          value: _month,
                          items: {for (final m in months) m: m},
                          onChanged: (v) =>
                              setState(() => _month = v)),
                      const SizedBox(height: 8),
                      if (sold.isEmpty)
                        const Text('No sales entry for this month.')
                      else
                        line('Profit from sales entries', profit),
                      line('Kharcha (packaging and other)', -k.counted),
                      if (sold.isNotEmpty)
                        line('Profit after kharcha', profit - k.counted,
                            bold: true),
                      for (final x in k.skipped.entries)
                        Text(
                            '${x.key} ${rs(x.value)} not taken again: already '
                            'in the sales entry.',
                            style: const TextStyle(color: AppColors.muted)),
                      if (me?.isAdmin != false)
                        SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('We claim GST credit'),
                            subtitle: const Text(
                                'Ask your CA. On: bills with your GSTIN count '
                                'without GST.'),
                            value: credit,
                            onChanged: (v) => unawaited(col('settings')
                                .doc('expenses')
                                .set({'gstCredit': v},
                                    SetOptions(merge: true)))),
                    ]),
              ),
            );
          },
        ),
      );
}
