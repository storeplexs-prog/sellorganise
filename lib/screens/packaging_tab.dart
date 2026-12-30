import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../popup.dart';
import '../ui.dart';
import '../widgets.dart';
import 'ims/common.dart';

/// Packaging material in hand: bought through Kharcha, taken out here.
class PackagingTab extends StatelessWidget {
  const PackagingTab({super.key});

  static bool _low(Map<String, dynamic> d) => n(d['qty']) <= n(d['low'] ?? 10);

  Future<void> _change(BuildContext context, Doc doc) async {
    final d = doc.data();
    var used = '', low = '${d['low'] ?? 10}';
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text(s(d['name'])),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Pieces used now'),
                    onChanged: (v) => used = v),
                const SizedBox(height: 10),
                TextFormField(
                    initialValue: low,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Warn when this many are left'),
                    onChanged: (v) => low = v),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Go back')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Save')),
              ],
            ));
    if (ok != true) return;
    final u = n(used.trim());
    if (u < 0 || u > n(d['qty'])) {
      if (context.mounted) {
        showPopup(context, 'Only ${d['qty']} are in stock.', wrong: true);
      }
      return;
    }
    unawaited(doc.reference.set({
      if (u > 0) 'qty': FieldValue.increment(-u),
      'low': n(low.trim()),
    }, SetOptions(merge: true)).catchError(
        (Object e) => debugPrint('Packaging: $e')));
  }

  @override
  Widget build(BuildContext context) => QueryList(
        query: col('packaging'),
        builder: (context, docs) {
          final sorted = [...docs]..sort((a, b) {
              final x = _low(a.data()) ? 0 : 1, y = _low(b.data()) ? 0 : 1;
              return x != y
                  ? x - y
                  : s(a.data()['name']).compareTo(s(b.data()['name']));
            });
          return Column(children: [
            if (docs.isEmpty)
              const EmptyNote('Packaging bought through Kharcha shows here.'),
            for (final d in sorted)
              RowCard(
                onTap: () => _change(context, d),
                title: s(d.data()['name']),
                subtitle: 'Tap to take out used pieces',
                under: _low(d.data())
                    ? Pill('Low stock', AppColors.red)
                    : null,
                right: [Figure('In stock', '${d.data()['qty'] ?? 0}')],
              ),
          ]);
        },
      );
}
