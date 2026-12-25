import 'package:flutter/material.dart';

import '../bulk.dart';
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

/// Order IDs typed or pasted together, without blanks or repeats.
List<String> splitIds(String text) => {
      for (final x in text.split(RegExp(r'[\s,;]+')))
        if (x.isNotEmpty) x
    }.toList();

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

  /// Many IDs at once, one on each line (or with commas).
  Future<void> _paste(List<Doc> docs) async {
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hand over many orders'),
        content: SizedBox(
          width: 420,
          child: TextField(
              controller: text,
              minLines: 6,
              maxLines: 12,
              autofocus: true,
              decoration: const InputDecoration(
                  hintText: 'Paste order IDs, one on each line')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Add to dispatch')),
        ],
      ),
    );
    if (ok != true) return;
    for (final id in splitIds(text.text)) {
      if (!mounted) return;
      await _scan(docs, id);
    }
  }

  /// Hands over every packed order of the chosen accounts in one go.
  Future<void> _quick(List<Doc> docs) async {
    final counts = <String, int>{
      for (final a in {for (final d in docs) s(d.data()['account'])})
        a: orderCount(docs
            .map((d) => d.data())
            .where((o) => s(o['account']) == a))
    };
    if (counts.isEmpty) return toast(context, 'No packed orders to hand over');
    final chosen = counts.keys.toSet();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: const Text('Quick dispatch'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final e in counts.entries)
                  CheckboxListTile(
                    value: chosen.contains(e.key),
                    title: Text(e.key.isEmpty ? 'No account' : e.key),
                    subtitle: Text('${e.value} orders'),
                    onChanged: (v) => set(() => v == true
                        ? chosen.add(e.key)
                        : chosen.remove(e.key)),
                  ),
              ]),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: chosen.isEmpty
                    ? null
                    : () => Navigator.pop(context, true),
                child: const Text('Mark handed over')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final hit = [
      for (final d in docs)
        if (chosen.contains(s(d.data()['account']))) d.reference
    ];
    await writeMany(hit, {'status': 'Shipped'});
    if (mounted) toast(context, 'Handed over ${hit.length} lines');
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
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                  onPressed: () => _paste(docs),
                  icon: const Icon(Icons.content_paste, size: 18),
                  label: const Text('Paste many IDs')),
              OutlinedButton.icon(
                  onPressed: () => _quick(docs),
                  icon: const Icon(Icons.local_shipping_outlined, size: 18),
                  label: const Text('Quick dispatch')),
            ]),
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
