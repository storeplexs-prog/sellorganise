import 'package:flutter/material.dart';

import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../camera_scan.dart';

/// Scan a shelf once, then each product: every scan adds one piece there.
class ScanInventory extends StatefulWidget {
  const ScanInventory(this.d, {super.key});
  final ImsData d;

  @override
  State<ScanInventory> createState() => _ScanInventoryState();
}

/// The master SKU a scanned code means: the SKU itself or its Product ID.
Msku? scanned(String code, Map<String, Msku> all) {
  final k = code.trim().toLowerCase();
  if (k.isEmpty) return null;
  for (final m in all.values) {
    if (m.code.toLowerCase() == k ||
        '${m.info['productId'] ?? ''}'.toLowerCase() == k) {
      return m;
    }
  }
  return null;
}

class _ScanInventoryState extends State<ScanInventory> {
  final _shelf = TextEditingController();
  final _code = TextEditingController();
  final _focus = FocusNode();
  final _counts = <String, int>{};
  String _note = '';
  bool _saving = false;

  @override
  void dispose() {
    _shelf.dispose();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _scan(String text) {
    final m = scanned(text, widget.d.all);
    setState(() {
      if (m == null) {
        _note = '"${text.trim()}" is not a master SKU or Product ID';
      } else if (m.isBundle && !m.kit) {
        _note = '${m.code} is a bundle. Scan its items';
      } else {
        _counts[m.code] = (_counts[m.code] ?? 0) + 1;
        _note = '';
      }
    });
    _code.clear();
    _focus.requestFocus();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final shelf = _shelf.text.trim();
    final plan = planEntries([
      for (final e in _counts.entries)
        Entry(AdjType.add, e.key, e.value, shelf: shelf)
    ], widget.d.all);
    try {
      if (plan.errors.isNotEmpty) throw plan.errors.first;
      await ensureNames(
          'shelves', plan.changes.map((c) => c.shelf), widget.d.shelves);
      await saveChanges(plan.changes, 'Scan inventory');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _note = 'Not saved: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Scan inventory'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: _shelf,
                  autofocus: true,
                  onSubmitted: (_) => _focus.requestFocus(),
                  decoration: const InputDecoration(
                      labelText: 'Shelf (empty = each SKU\'s own shelf)')),
              const SizedBox(height: 10),
              TextField(
                  controller: _code,
                  focusNode: _focus,
                  onSubmitted: _scan,
                  decoration: InputDecoration(
                      suffixIcon: cameraButton(context, _scan,
                          status: () => _note.isEmpty
                              ? '${_counts.length} SKUs scanned'
                              : _note),
                      labelText: 'Scan product barcode, then Enter')),
              if (_note.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_note,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error))),
              for (final e in _counts.entries)
                ListTile(
                  dense: true,
                  title: Text(e.key),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('${e.value}'),
                    IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.close),
                        onPressed: () =>
                            setState(() => _counts.remove(e.key))),
                  ]),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _counts.isEmpty || _saving ? null : _save,
              child: const Text('Add to stock')),
        ],
      );
}
