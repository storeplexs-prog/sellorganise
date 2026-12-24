import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';
import '../widgets.dart';

/// The order IDs still to be scanned before the courier leaves.
List<String> toVerify(Iterable<Map<String, dynamic>> orders) => [
      for (final id in {
        for (final o in orders)
          if (s(o['status']) == 'Ready to ship') s(o['orderId'])
      })
        id
    ]..sort();

/// Scan every parcel while handing it to the courier. A scanned order is
/// marked dispatched; what stays on the list has not gone.
class DispatchPage extends StatefulWidget {
  const DispatchPage({super.key});

  @override
  State<DispatchPage> createState() => _DispatchPageState();
}

class _DispatchPageState extends State<DispatchPage> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  final _log = <(bool, String)>[];

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _scan(List<Doc> docs, String raw) async {
    final code = raw.trim();
    _code.clear();
    _focus.requestFocus();
    if (code.isEmpty) return;
    final hit = [
      for (final d in docs)
        if (s(d.data()['orderId']).toLowerCase() == code.toLowerCase()) d
    ];
    if (hit.isEmpty) {
      setState(() => _log.insert(0, (false, 'Not ready to ship: $code')));
      return;
    }
    for (final d in hit) {
      await d.reference.update({'status': 'Shipped', 'dispatchChecked': true});
    }
    if (mounted) setState(() => _log.insert(0, (true, 'Handed over: $code')));
  }

  @override
  Widget build(BuildContext context) => QueryList(
        query: col('orders').where('status', isEqualTo: 'Ready to ship'),
        builder: (context, docs) {
          final left = toVerify(docs.map((d) => d.data()));
          return ListView(padding: const EdgeInsets.all(20), children: [
            TextField(
              controller: _code,
              focusNode: _focus,
              autofocus: true,
              onSubmitted: (v) => _scan(docs, v),
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.qr_code_scanner),
                  hintText: 'Scan each parcel at handover, then press Enter'),
            ),
            const SizedBox(height: 12),
            for (final (ok, text) in _log.take(5))
              ListTile(
                  dense: true,
                  leading: Icon(ok ? Icons.check_circle : Icons.error,
                      color: ok ? AppColors.green : AppColors.red),
                  title: Text(text)),
            AppCard(
              title: 'Still to hand over',
              subtitle: '${left.length} order${left.length == 1 ? '' : 's'}',
              child: Column(children: [
                for (final id in left.take(100))
                  ListTile(dense: true, title: Text(id)),
              ]),
            ),
          ]);
        },
      );
}
