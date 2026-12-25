import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../ims/files.dart';
import '../../data.dart';
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../stock_file.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'priority_card.dart';

/// Takes the stock file of a panel and gives it back with our quantities.
class StockFilesPage extends StatefulWidget {
  const StockFilesPage(this.d, {super.key});
  final ImsData d;

  @override
  State<StockFilesPage> createState() => _StockFilesPageState();
}

class _StockFilesPageState extends State<StockFilesPage> {
  String? _account;
  StockFile? _file;
  String _name = '';
  bool _busy = false;

  Future<void> _fill() async {
    final account = _account!;
    final picked = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Stock file', extensions: [
        'xlsx',
        'xlsm',
        'csv'
      ], mimeTypes: [
        'text/csv',
        'text/comma-separated-values',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'application/vnd.ms-excel.sheet.macroenabled.12',
      ]),
    ]);
    if (picked == null || !mounted) return;
    setState(() {
      _busy = true;
      _file = null;
    });
    try {
      final d = widget.d;
      final links = {
        for (final l in d.links)
          if (l.account == account && l.master.isNotEmpty)
            l.sku.toLowerCase(): l.master
      };
      final priority =
          (await col('settings').doc('priority').get()).data();
      int? qtyOf(String sku) {
        final code = links[sku.toLowerCase()] ?? findCode(sku, d.all.keys);
        final m = code == null ? null : d.all[code];
        final q = m == null ? null : d.sellableOf(m);
        return q == null
            ? null
            : priorityQty(q < 0 ? 0 : q.floor(), account, priority);
      }

      final file = fillStockFile(await picked.readAsBytes(), qtyOf,
          amazonSkus: [
            for (final l in d.links)
              if (l.account == account && l.sku.isNotEmpty) l.sku
          ]);
      // A wrong account would give the file another account's stock.
      if (!account.toLowerCase().contains(file.platform.toLowerCase())) {
        throw FormatException('This is a ${file.platform} file. '
            'Choose a ${file.platform} account');
      }
      if (mounted) {
        setState(() {
          _file = file;
          _name = 'filled-${picked.name}';
        });
      }
    } catch (e) {
      if (mounted) {
        toast(context, e is FormatException ? e.message : 'Failed: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _file;
    return ListView(padding: const EdgeInsets.all(16), children: [
      AppCard(
        title: 'Stock files for panels',
        subtitle: 'Download the stock file from Flipkart, Meesho or Amazon, '
            'fill it here, then upload it back. Items with no stock added '
            'are left as they are.',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DropdownButtonFormField<String>(
            initialValue: _account,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Account *'),
            items: [
              for (final a in widget.d.accounts)
                DropdownMenuItem(value: a, child: Text(a))
            ],
            onChanged: _busy
                ? null
                : (v) => setState(() {
                      _account = v;
                      _file = null;
                    }),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
              onPressed: _account == null || _busy ? null : _fill,
              icon: const Icon(Icons.upload_file, size: 18),
              label: const Text('Choose the panel file')),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
        ]),
      ),
      const SizedBox(height: 10),
      PriorityCard(accounts: widget.d.accounts),
      if (f != null) ...[
        const SizedBox(height: 10),
        AppCard(
          title: '${f.filled} SKUs filled',
          subtitle: f.platform == 'Amazon'
              ? 'Only for items you ship yourself, not FBA.'
              : 'Check the file, then upload it on ${f.platform}.',
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FilledButton.icon(
                onPressed: f.filled == 0
                    ? null
                    : () => giveFile(context, _name, f.bytes),
                icon: const Icon(Icons.download, size: 18),
                label: const Text('Save file')),
            if (f.skipped.isNotEmpty) ...[
              const SizedBox(height: 12),
              SelectableText(
                  '${f.skipped.length} left unchanged (link them or add '
                  'stock): ${f.skipped.take(40).join(', ')}'
                  '${f.skipped.length > 40 ? ' …' : ''}'),
            ],
          ]),
        ),
      ],
    ]);
  }
}
