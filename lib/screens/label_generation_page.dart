import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../label_docs.dart';
import '../ui.dart';
import '../widgets.dart';
import 'camera_scan.dart';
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
  final _runs = col('settings').doc('labelRuns');
  bool _busy = false;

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

  /// Makes the labels of the typed IDs again and notes the run.
  Future<void> _make(List<String> codes) async {
    setState(() => _busy = true);
    try {
      final orders = <Map<String, dynamic>>[];
      final unknown = <String>[];
      for (final c in codes.take(100)) {
        final found = await _find(c);
        found.isEmpty ? unknown.add(c) : orders.addAll(found);
      }
      if (!mounted) return;
      final done = orders.isEmpty
          ? <String>{}
          : await downloadOrderDocs(context, orders, DocKind.label,
              fresh: true);
      final ids = {for (final o in orders) s(o['orderId'])};
      final bad = [...unknown, ...ids.difference(done)];
      final old = ((await _runs.get()).data()?['list'] as List?) ?? const [];
      await _runs.set({
        'list': [
          {
            'at': DateTime.now().millisecondsSinceEpoch,
            'orders': ids.take(100).toList(),
            'failed': bad.length,
            'bad': bad.take(100).toList(),
          },
          ...old.take(29),
        ]
      });
    } catch (e) {
      if (mounted) toast(context, 'Could not make: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _enter() async {
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Regenerate labels'),
        content: SizedBox(
          width: 440,
          child: TextField(
            controller: text,
            autofocus: true,
            minLines: 7,
            maxLines: 12,
            decoration: InputDecoration(
                suffixIcon: cameraButton(context,
                    (v) => text.text = '${text.text}$v\n',
                    status: () => '${text.text.trim().split('\n').length} added'),
                labelText: 'Tracking IDs / Order IDs',
                hintText: 'Enter each ID on a separate line'),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Submit')),
        ],
      ),
    );
    final codes = text.text
        .split(RegExp(r'[\s,]+'))
        .where((c) => c.isNotEmpty)
        .toList();
    if (ok == true && codes.isNotEmpty && mounted) await _make(codes);
  }

  Future<List<Map<String, dynamic>>> _ordersOf(List ids) async {
    final orders = <Map<String, dynamic>>[];
    for (final id in ids) {
      orders.addAll(await _find('$id'));
    }
    return orders;
  }

  Future<void> _again(List ids, DocKind kind) async {
    final orders = await _ordersOf(ids);
    if (mounted) await downloadOrderDocs(context, orders, kind);
  }

  void _list(String title, List ids) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                  child: SelectableText(
                      ids.isEmpty ? 'Nothing here.' : ids.join('\n')))),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'))
          ],
        ),
      );

  Widget _line(List<Widget> cells, {bool head = false}) => Container(
        color: head ? const Color(0x11000000) : null,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(children: [
          for (final (i, c) in cells.indexed)
            Expanded(flex: i == 1 ? 4 : 3, child: Center(child: c)),
        ]),
      );

  Widget _head(List<String> names) => _line([
        for (final t in names)
          Text(t,
              textAlign: TextAlign.center,
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5))
      ], head: true);

  Widget _text(String t) => Text(t,
      textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5));

  Widget _tool() => AppCard(
        title: 'Regenerate label tool',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FilledButton(
              onPressed: _busy ? null : _enter,
              child: Text(_busy ? 'Working…' : 'Enter Order/Tracking ID')),
          const SizedBox(height: 10),
          _head(const ['Order/Tracking ID', 'Created on', 'Status', 'Actions']),
          StreamBuilder(
            stream: _runs.snapshots(),
            builder: (context, snap) {
              final list = [
                for (final r
                    in (snap.data?.data()?['list'] as List?) ?? const [])
                  r as Map
              ];
              if (list.isEmpty) {
                return Padding(
                    padding: const EdgeInsets.all(20),
                    child: _text('Nothing yet.'));
              }
              return ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ListView(shrinkWrap: true, children: [
                  for (final r in list) _run(r),
                ]),
              );
            },
          ),
        ]),
      );

  Widget _run(Map r) {
    final ids = (r['orders'] as List?) ?? const [];
    final failed = n(r['failed']).toInt();
    return _line([
      TextButton(
          onPressed: () => _list('Orders', ids),
          child: const Text('view list')),
      _text(whenText(n(r['at']))),
      Column(mainAxisSize: MainAxisSize.min, children: [
        const Pill('Processed', AppColors.green),
        if (failed > 0)
          InkWell(
            onTap: () => _list('Failed', (r['bad'] as List?) ?? const []),
            child: Text('$failed Failure',
                style: const TextStyle(color: AppColors.red, fontSize: 11.5)),
          ),
      ]),
      PopupMenuButton<DocKind>(
        tooltip: 'Actions',
        onSelected: (k) => _again(ids, k),
        itemBuilder: (_) => const [
          PopupMenuItem(value: DocKind.label, child: Text('Download labels')),
          PopupMenuItem(
              value: DocKind.invoice, child: Text('Download invoices')),
          PopupMenuItem(value: DocKind.both, child: Text('Download combined')),
        ],
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Actions',
              style: TextStyle(
                  color: AppColors.primary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700)),
          Icon(Icons.arrow_drop_down, color: AppColors.primary),
        ]),
      ),
    ]);
  }

  /// Packed orders whose label was never printed, account by account.
  Widget _summary() => StreamBuilder(
        stream: col('orders')
            .where('status', isEqualTo: 'Ready to ship')
            .snapshots(),
        builder: (context, snap) {
          final by = <String, List<Map<String, dynamic>>>{};
          for (final d in snap.data?.docs ?? const []) {
            if (isGhost(d.data()) || d.data()['labelAt'] != null) continue;
            (by[s(d.data()['account'])] ??= []).add(d.data());
          }
          int count(List<Map<String, dynamic>> l) =>
              {for (final o in l) s(o['orderId'])}.length;
          final total = by.values.fold<int>(0, (a, l) => a + count(l));
          return AppCard(
            title: 'Label printing summary',
            child: Column(children: [
              Text('$total',
                  style: const TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary)),
              const Text('Total prints pending'),
              const SizedBox(height: 12),
              _line([
                for (final t in const ['Channel', 'Prints pending', ''])
                  Text(t,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 12.5))
              ], head: true),
              for (final e in by.entries)
                _line([
                  _text(e.key),
                  _text('${count(e.value)}'),
                  TextButton(
                      onPressed: () => downloadOrderDocs(
                          context, e.value, DocKind.label),
                      child: const Text('Print')),
                ]),
              if (by.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton(
                      onPressed: () => downloadOrderDocs(context,
                          [for (final l in by.values) ...l], DocKind.label),
                      child: const Text('Print all pending labels')),
                ),
            ]),
          );
        },
      );

  /// Every print of the last 3 days, one line per download.
  Widget _history() => AppCard(
        title: 'Label printing history',
        subtitle: 'Last 3 days',
        child: StreamBuilder(
          stream: col('orders')
              .where('labelAt',
                  isGreaterThanOrEqualTo: DateTime.now()
                      .subtract(const Duration(days: 3))
                      .millisecondsSinceEpoch)
              .snapshots(),
          builder: (context, snap) {
            final by = <int, List<Map<String, dynamic>>>{};
            for (final d in snap.data?.docs ?? const []) {
              if (isGhost(d.data())) continue;
              (by[n(d.data()['labelAt']).toInt()] ??= []).add(d.data());
            }
            if (by.isEmpty) return const Text('Nothing printed.');
            final times = by.keys.toList()..sort((a, b) => b.compareTo(a));
            return Column(children: [
              _head(const ['Channel', 'Printed on', 'Orders', '']),
              for (final at in times.take(50))
                _line([
                  _text({for (final o in by[at]!) s(o['account'])}.join(', ')),
                  _text(whenText(at)),
                  _text('${{for (final o in by[at]!) s(o['orderId'])}.length}'),
                  TextButton(
                      onPressed: () => downloadOrderDocs(
                          context, by[at]!, DocKind.label),
                      child: const Text('Print again')),
                ]),
            ]);
          },
        ),
      );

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
          child: LayoutBuilder(
            builder: (context, box) => Column(children: [
              if (box.maxWidth >= 900)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: _tool()),
                  const SizedBox(width: 12),
                  Expanded(child: _summary()),
                ])
              else ...[
                _tool(),
                const SizedBox(height: 12),
                _summary(),
              ],
              const SizedBox(height: 12),
              _history(),
            ]),
          ),
        ),
      ]);
}
