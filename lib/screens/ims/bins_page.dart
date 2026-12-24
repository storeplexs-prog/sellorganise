import 'package:flutter/material.dart';

import '../../data.dart';
import '../../ims/logic.dart';
import '../../ims/shelf_labels.dart';
import '../../ims/store.dart';
import '../../widgets.dart';
import 'common.dart';

/// Pieces of every kind lying on [shelf].
num unitsOn(Iterable<Msku> items, String shelf) => items.fold<num>(
    0, (a, m) => a + m.at(shelf, true) + m.at(shelf, false));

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
      ]),
      if (shelves.isEmpty) const EmptyNote('No bin yet.'),
      for (final x in shelves)
        Card(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: ListTile(
            title: Text(x),
            subtitle: Text(
                '${d.items.where((m) => m.shelf == x).length} SKUs · '
                '${qtyText(unitsOn(d.items, x))} pieces'),
            trailing: IconButton(
                tooltip: 'Delete bin',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(x)),
          ),
        ),
    ]);
  }
}
