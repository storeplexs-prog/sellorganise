import 'package:flutter/material.dart';

import '../../data.dart';
import '../../ims/files.dart';
import '../../ims/logic.dart';
import '../../ims/shelf_labels.dart';
import '../../ims/store.dart';
import '../../ims/xlsx.dart';
import '../../widgets.dart';
import 'common.dart';

/// Pieces of every kind lying on [shelf].
num unitsOn(Iterable<Msku> items, String shelf) => items.fold<num>(
    0, (a, m) => a + m.at(shelf, true) + m.at(shelf, false));

/// Bin name -> capacity (null if not given) from a sheet with a header row.
Map<String, num?> binRows(List<List<String>> rows) => {
      for (final r in rows.skip(1))
        if (r.isNotEmpty && r[0].trim().isNotEmpty && !r[0].contains('/'))
          r[0].trim(): r.length > 1 ? num.tryParse(r[1].trim()) : null
    };

/// Shelves and bins: add, remove and print their barcodes.
class BinsPage extends StatefulWidget {
  const BinsPage(this.d, {super.key});
  final ImsData d;

  @override
  State<BinsPage> createState() => _BinsPageState();
}

class _BinsPageState extends State<BinsPage> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    // Several bins can be typed at once, separated by commas.
    final names = [
      for (final x in _name.text.split(','))
        if (x.trim().isNotEmpty && !x.contains('/')) x.trim()
    ];
    if (names.isEmpty) return;
    try {
      await ensureNames('shelves', names, widget.d.shelves);
      _name.clear();
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    }
  }

  Future<void> _capacity(String shelf, num? now) async {
    final out = await showRecordForm(context,
        title: 'Capacity of $shelf',
        fields: const [
          FieldSpec('capacity', 'Most pieces it holds', type: FieldType.number)
        ],
        initial: {'capacity': now});
    final v = out?['capacity'];
    if (v is! num || v < 0) return;
    await col('shelves').doc(shelf).set({'name': shelf, 'capacity': v});
  }

  /// A sheet with the bin names and, if wanted, how many pieces each holds.
  Future<void> _upload() async {
    final f = await pickSheet();
    if (f == null) return;
    try {
      final rows = binRows(readSheet(f.$2));
      await mergeDocs({
        for (final e in rows.entries)
          col('shelves').doc(e.key): {
            'name': e.key,
            if (e.value != null) 'capacity': e.value,
          }
      });
      if (mounted) toast(context, '${rows.length} bins saved');
    } catch (e) {
      if (mounted) toast(context, 'Could not read the sheet: $e');
    }
  }

  Future<void> _delete(String shelf) async {
    final used = widget.d.items
        .any((m) => m.shelf == shelf) || unitsOn(widget.d.items, shelf) != 0;
    if (used) {
      toast(context, '$shelf still has SKUs or stock on it');
      return;
    }
    try {
      await col('shelves').doc(shelf).delete();
    } catch (e) {
      if (mounted) toast(context, 'Not deleted: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final shelves = d.shelves.toList()..sort();
    return ListView(padding: const EdgeInsets.only(bottom: 40), children: [
      ToolBar(children: [
        SizedBox(
          width: 260,
          child: TextField(
            controller: _name,
            onSubmitted: (_) => _add(),
            decoration: const InputDecoration(
                hintText: 'New bin names, e.g. A1, A2'),
          ),
        ),
        FilledButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add bin')),
        OutlinedButton.icon(
            onPressed: () => giveShelfLabels(context, shelves),
            icon: const Icon(Icons.qr_code, size: 18),
            label: const Text('Barcodes')),
        OutlinedButton.icon(
            onPressed: _upload,
            icon: const Icon(Icons.upload_file, size: 18),
            label: const Text('Bulk upload')),
        TextButton.icon(
            onPressed: () => giveSheet(context, 'bins.xlsx', [
                  ['Bin', 'Capacity'],
                  for (final x in shelves) [x, ''],
                ]),
            icon: const Icon(Icons.download, size: 18),
            label: const Text('Sheet')),
      ]),
      if (shelves.isEmpty) const EmptyNote('No bin yet.'),
      StreamBuilder(
        stream: col('shelves').snapshots(),
        builder: (context, snap) {
          final capacity = <String, num>{
            for (final doc in snap.data?.docs ?? const [])
              if (doc.data()['capacity'] is num)
                doc.id: doc.data()['capacity'] as num
          };
          return Column(children: [
            for (final x in shelves)
        Card(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: ListTile(
            title: Text(x),
            subtitle: Text(
                '${d.items.where((m) => m.shelf == x).length} SKUs · '
                '${qtyText(unitsOn(d.items, x))} pieces'
                '${capacity[x] == null ? '' : ' of ${qtyText(capacity[x]!)}'}'),
            onTap: () => _capacity(x, capacity[x]),
            trailing: IconButton(
                tooltip: 'Delete bin',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(x)),
          ),
        ),
          ]);
        },
      ),
    ]);
  }
}
