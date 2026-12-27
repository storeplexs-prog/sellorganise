import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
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

/// Meesho has no API, so its stock goes as a file. The panel's inventory file
/// is kept here once, then filled with today's stock whenever it is wanted.
/// Flipkart and Amazon get their stock through the API.
class StockFilesPage extends StatefulWidget {
  const StockFilesPage(this.d, {super.key});
  final ImsData d;

  @override
  State<StockFilesPage> createState() => _StockFilesPageState();
}

class _StockFilesPageState extends State<StockFilesPage> {
  String? _account;
  Uint8List? _template;
  String _saved = '';
  List<String> _skipped = const [];
  int? _filled;
  bool _busy = false;

  List<String> get _accounts => [
        for (final a in widget.d.accounts)
          if (a.toLowerCase().contains('meesho')) a
      ];

  @override
  void initState() {
    super.initState();
    if (_accounts.isNotEmpty) _choose(_accounts.first);
  }

  DocumentReference<Map<String, dynamic>> _doc(String account) =>
      col('stockTemplates').doc(account.replaceAll('/', '-'));

  Future<void> _choose(String account) async {
    setState(() {
      _account = account;
      _template = null;
      _filled = null;
      _busy = true;
    });
    try {
      final data = (await _doc(account).get()).data();
      if (mounted && _account == account && data != null) {
        setState(() {
          _template = (data['data'] as Blob).bytes;
          _saved = s(data['on']);
        });
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not load the saved file: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<StockFile> _fill(Uint8List bytes) async {
    final d = widget.d, account = _account!;
    final links = {
      for (final l in d.links)
        if (l.account == account && l.master.isNotEmpty)
          l.sku.toLowerCase(): l.master
    };
    final priority = (await col('settings').doc('priority').get()).data();
    int? qtyOf(String sku) {
      final code = links[sku.toLowerCase()] ?? findCode(sku, d.all.keys);
      final m = code == null ? null : d.all[code];
      final q = m == null ? null : d.sellableOf(m);
      return q == null
          ? null
          : priorityQty(q < 0 ? 0 : q.floor(), account, priority);
    }

    final file = fillStockFile(bytes, qtyOf);
    if (file.platform != 'Meesho') {
      throw const FormatException('Choose the Meesho inventory file');
    }
    return file;
  }

  Future<void> _keep() async {
    final picked = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Meesho inventory file', extensions: [
        'xlsx'
      ], mimeTypes: [
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      ]),
    ]);
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final bytes = await picked.readAsBytes();
      await _fill(bytes); // refuses another panel's file
      if (bytes.length > 900000) {
        throw const FormatException('This file is too big to keep');
      }
      final today = DateTime.now().toIso8601String().substring(0, 10);
      await _doc(_account!).set({'data': Blob(bytes), 'on': today});
      if (mounted) {
        setState(() {
          _template = bytes;
          _saved = today;
          _filled = null;
        });
        toast(context, 'Meesho file saved');
      }
    } catch (e) {
      if (mounted) {
        toast(context, e is FormatException ? e.message : 'Failed: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download() async {
    setState(() => _busy = true);
    try {
      final file = await _fill(_template!);
      if (!mounted) return;
      setState(() {
        _filled = file.filled;
        _skipped = file.skipped;
      });
      if (file.filled == 0) {
        toast(context, 'No SKU has stock yet. Link SKUs and add stock first');
        return;
      }
      final today = DateTime.now().toIso8601String().substring(0, 10);
      await giveFile(context, 'Meesho-Inventory-$today.xlsx', file.bytes);
    } catch (e) {
      if (mounted) toast(context, 'Failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final have = _template != null;
    return ListView(padding: const EdgeInsets.all(16), children: [
      AppCard(
        title: 'Meesho inventory file',
        subtitle: 'Add the inventory file from the Meesho panel once. After '
            'that, download it with today\'s stock and upload it on Meesho. '
            'Flipkart and Amazon stock goes by API (Channels, Stock update).',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_accounts.isEmpty)
            const Text('Add a Meesho channel first.')
          else
            DropdownButtonFormField<String>(
              initialValue: _account,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Meesho account'),
              items: [
                for (final a in _accounts)
                  DropdownMenuItem(value: a, child: Text(a))
              ],
              onChanged: _busy ? null : (v) => _choose(v!),
            ),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 10, children: [
            if (have)
              FilledButton.icon(
                  onPressed: _busy ? null : _download,
                  icon: const Icon(Icons.download, size: 18),
                  label: const Text('Download today\'s file')),
            OutlinedButton.icon(
                onPressed: _account == null || _busy ? null : _keep,
                icon: const Icon(Icons.upload_file, size: 18),
                label: Text(have ? 'Change Meesho file' : 'Add Meesho file')),
          ]),
          if (have) ...[
            const SizedBox(height: 8),
            Text('File added on $_saved. Add a new one after you make new '
                'listings on Meesho.'),
          ],
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          if (_filled != null) ...[
            const SizedBox(height: 12),
            Text('$_filled rows filled.'),
            if (_skipped.isNotEmpty)
              SelectableText(
                  '${_skipped.length} left empty (link them or add stock): '
                  '${_skipped.take(40).join(', ')}'
                  '${_skipped.length > 40 ? ' …' : ''}'),
          ],
        ]),
      ),
      const SizedBox(height: 10),
      PriorityCard(accounts: widget.d.accounts),
    ]);
  }
}
