import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../label_docs.dart';
import '../ui.dart';
import '../widgets.dart';
import 'order_table.dart';

const _sizes = {'3x5': '3 x 5 in', '4x6': '4 x 6 in', 'a4': 'A4 full'};

/// Make labels and invoices again, see what waits to be printed, and choose
/// how downloads are sorted.
class LabelGenerationPage extends StatefulWidget {
  const LabelGenerationPage({super.key});

  @override
  State<LabelGenerationPage> createState() => _LabelGenerationPageState();
}

class _LabelGenerationPageState extends State<LabelGenerationPage> {
  final _code = TextEditingController();
  final _runs = col('settings').doc('labelRuns');
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _find(String code) async {
    for (final (field, value) in [
      ('orderId', code),
      ('orderId', code.toUpperCase()),
      ('tracking', code),
      ('tracking', code.toUpperCase()),
    ]) {
      final got =
          await col('orders').where(field, isEqualTo: value).limit(50).get();
      if (got.docs.isNotEmpty) return [for (final d in got.docs) d.data()];
    }
    return const [];
  }

  Future<void> _make(DocKind kind) async {
    final codes = _code.text
        .split(RegExp(r'[\s,]+'))
        .where((c) => c.isNotEmpty)
        .toList();
    if (codes.isEmpty) return toast(context, 'Enter an order or tracking ID');
    setState(() => _busy = true);
    try {
      final orders = <Map<String, dynamic>>[];
      final unknown = <String>[];
      for (final c in codes.take(100)) {
        final found = await _find(c);
        found.isEmpty ? unknown.add(c) : orders.addAll(found);
      }
      if (!mounted) return;
      if (unknown.isNotEmpty) toast(context, 'Not found: ${unknown.join(', ')}');
      if (orders.isNotEmpty) {
        final done =
            await downloadOrderDocs(context, orders, kind, fresh: true);
        await _log(orders, done);
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not make: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _log(
      List<Map<String, dynamic>> orders, Set<String> done) async {
    final ids = {for (final o in orders) s(o['orderId'])};
    final old = ((await _runs.get()).data()?['list'] as List?) ?? const [];
    await _runs.set({
      'list': [
        {
          'at': DateTime.now().millisecondsSinceEpoch,
          'orders': ids.take(100).toList(),
          'failed': ids.difference(done).length,
        },
        ...old.take(29),
      ]
    });
  }

  Future<void> _settings() async {
    final saved = await labelPrefs();
    if (!mounted) return;
    String pick(String key, Map<String, String> all) =>
        all.containsKey(s(saved[key])) ? s(saved[key]) : all.keys.first;
    var sort = pick('sort', labelSorts);
    var size = pick('size', _sizes);
    var folders = pick('folders', zipFolders);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) {
          Widget box(String label, String value, Map<String, String> all,
                  void Function(String) change) =>
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String>(
                  value: value,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: label),
                  items: [
                    for (final e in all.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value))
                  ],
                  onChanged: (v) => set(() => change(v ?? value)),
                ),
              );
          return AlertDialog(
            title: const Text('Label settings'),
            content: SizedBox(
              width: 420,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                box('Label sorting', sort, labelSorts, (v) => sort = v),
                box('Label size', size, _sizes, (v) => size = v),
                box('ZIP folders', folders, zipFolders, (v) => folders = v),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Save')),
            ],
          );
        },
      ),
    );
    if (ok == true) {
      await col('settings')
          .doc('labelPrefs')
          .set({'sort': sort, 'size': size, 'folders': folders},
              SetOptions(merge: true));
    }
  }

  @override
  Widget build(BuildContext context) => ListView(children: [
        PageHead('Label Generation', onSettings: _settings),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            AppCard(
              title: 'Regenerate label',
              subtitle: 'Order or tracking IDs, with a space or comma between',
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                        controller: _code,
                        minLines: 1,
                        maxLines: 4,
                        decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search))),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final (text, kind) in const [
                        ('Labels', DocKind.label),
                        ('Invoices', DocKind.invoice),
                        ('Combined', DocKind.both),
                      ])
                        FilledButton(
                            onPressed: _busy ? null : () => _make(kind),
                            child: Text(text)),
                    ]),
                  ]),
            ),
            const SizedBox(height: 12),
            StreamBuilder(
              stream: col('orders')
                  .where('status', isEqualTo: 'Ready to ship')
                  .snapshots(),
              builder: (context, snap) {
                final by = <String, List<Map<String, dynamic>>>{};
                for (final d in snap.data?.docs ?? const []) {
                  (by[s(d.data()['account'])] ??= []).add(d.data());
                }
                return AppCard(
                  title: 'Label printing summary',
                  subtitle: 'Packed orders waiting for handover',
                  child: Column(children: [
                    if (by.isEmpty) const Text('Nothing is waiting.'),
                    for (final e in by.entries)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(e.key),
                        subtitle: Text(
                            '${{for (final o in e.value) s(o['orderId'])}.length} orders'),
                        trailing: TextButton(
                            onPressed: () => downloadOrderDocs(
                                context, e.value, DocKind.label),
                            child: const Text('Download')),
                      ),
                  ]),
                );
              },
            ),
            const SizedBox(height: 12),
            StreamBuilder(
              stream: _runs.snapshots(),
              builder: (context, snap) {
                final from = DateTime.now()
                    .subtract(const Duration(days: 3))
                    .millisecondsSinceEpoch;
                final list = [
                  for (final r
                      in (snap.data?.data()?['list'] as List?) ?? const [])
                    if (n((r as Map)['at']) >= from) r
                ];
                return AppCard(
                  title: 'Label printing history',
                  subtitle: 'Last 3 days',
                  child: Column(children: [
                    if (list.isEmpty) const Text('Nothing yet.'),
                    for (final r in list)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(whenText(n(r['at']))),
                        subtitle: Text(
                            '${(r['orders'] as List).length} orders, ${n(r['failed']).toInt()} without a file'),
                        trailing: TextButton(
                            onPressed: () async {
                              final orders = <Map<String, dynamic>>[];
                              for (final id in r['orders'] as List) {
                                orders.addAll(await _find('$id'));
                              }
                              if (context.mounted) {
                                await downloadOrderDocs(
                                    context, orders, DocKind.both);
                              }
                            },
                            child: const Text('Download')),
                      ),
                  ]),
                );
              },
            ),
          ]),
        ),
      ]);
}
