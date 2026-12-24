import 'package:flutter/material.dart';

import '../../ims/logic.dart';
import '../../ims/shelf_labels.dart';
import '../../ims/store.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'common.dart';
import '../../bulk.dart';
import 'products_page.dart';

/// Shelf Mapping: where each master SKU is kept.
class ShelfPage extends StatefulWidget {
  const ShelfPage(this.d, {super.key, required this.go});
  final ImsData d;
  final ValueChanged<String> go;

  @override
  State<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends State<ShelfPage> {
  String _tab = 'Un-mapped';
  String _q = '';
  final _picked = <String>{};

  Future<void> _map(Msku m, String shelf) async {
    try {
      await ensureNames('shelves', [shelf], widget.d.shelves);
      await saveMaster(m.code, {'shelf': shelf});
      if (mounted) {
        toast(context,
            shelf.isEmpty ? '${m.code} un-mapped' : '${m.code} → $shelf');
      }
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final items = d.items.where((m) => m.active && (!m.isBundle || m.kit));
    final mapped = items.where((m) => m.shelf.isNotEmpty).toList();
    final un = items.where((m) => m.shelf.isEmpty).toList();
    final list = (_tab == 'Mapped' ? mapped : un)
        .where((m) =>
            '${m.code} ${m.name} ${m.shelf}'.toLowerCase().contains(_q))
        .toList();
    return Column(children: [
      ToolBar(children: [
        TabChips(
            tabs: {'Un-mapped': un.length, 'Mapped': mapped.length},
            value: _tab,
            onChanged: (v) => setState(() => _tab = v)),
        SearchBox(
            hint: 'Master SKU or shelf',
            onChanged: (v) => setState(() => _q = v)),
        OutlinedButton.icon(
            onPressed: () => widget.go('SKU Shelf Mapping'),
            icon: const Icon(Icons.upload_file, size: 18),
            label: const Text('Excel')),
        OutlinedButton.icon(
            onPressed: () => giveShelfLabels(context, d.shelves),
            icon: const Icon(Icons.qr_code, size: 18),
            label: const Text('Barcodes')),
      ]),
      BulkBar<Msku>(
        rows: list,
        keyOf: (m) => m.code,
        picked: _picked,
        onChanged: () => setState(() {}),
        actions: [
          BulkAction('Set shelf', Icons.shelves,
              (r) => bulkShelf(context, d, r)),
          if (_tab == 'Mapped')
            BulkAction('Remove shelf', Icons.link_off, (r) async {
              await saveMasters({for (final m in r) m.code: {'shelf': ''}});
              return true;
            }),
        ],
      ),
      Expanded(
        child: list.isEmpty
            ? EmptyNote(_tab == 'Mapped'
                ? 'No SKU has a shelf yet.'
                : 'Every SKU has a shelf.')
            : ListView.builder(
                padding: const EdgeInsets.only(top: 4, bottom: 40),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final m = list[i];
                  return Pickable(
                      key: ValueKey(m.code),
                      id: m.code,
                      picked: _picked,
                      onChanged: () => setState(() {}),
                      child: RowCard(
                    title: m.code,
                    subtitle: m.name,
                    right: [
                      PickField(
                        width: 220,
                        label: 'Shelf',
                        value: m.shelf,
                        options: shelfOptions(d),
                        allowNew: true,
                        onPicked: (v) => _map(m, v),
                      ),
                      if (m.shelf.isNotEmpty)
                        IconButton(
                          tooltip: 'Remove shelf',
                          icon: const Icon(Icons.link_off,
                              color: AppColors.muted),
                          onPressed: () => _map(m, ''),
                        ),
                    ],
                  ));
                },
              ),
      ),
    ]);
  }
}
