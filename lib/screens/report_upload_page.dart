import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../auto.dart';
import '../data.dart';
import '../import_orders.dart';
import '../ims/xlsx.dart';
import '../report_import.dart';
import '../ui.dart';
import '../widgets.dart';

/// Order and return reports of every panel, uploaded together. An order that
/// is already there is only updated, and stock follows by itself.
class ReportUploadPage extends StatefulWidget {
  const ReportUploadPage({super.key});

  @override
  State<ReportUploadPage> createState() => _ReportUploadPageState();
}

class _ReportUploadPageState extends State<ReportUploadPage> {
  final _reports = <PanelReport>[];
  final _done = <String>[];
  List<String> _bad = const [];
  List<String> _accounts = const [];
  Set<String> _linked = const {};
  DateTime _from = DateTime.now();
  bool _busy = false;

  Future<void> _pick() async {
    final files = await openFiles(acceptedTypeGroups: const [
      XTypeGroup(label: 'Reports', extensions: [
        'xlsx',
        'xls',
        'csv',
        'txt'
      ], mimeTypes: [
        'text/plain',
        'text/csv',
        'text/comma-separated-values',
        'application/csv',
        'application/vnd.ms-excel',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      ]),
    ]);
    if (files.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final accounts = [
        for (final d in (await col('accounts').orderBy('order').get()).docs)
          s(d.data()['name'])
      ];
      final skusOf = <String, Set<String>>{};
      final linked = <String>{
        for (final d in (await col('masterSkus').get()).docs) d.id.toLowerCase()
      };
      for (final d in (await col('listingMap').get()).docs) {
        final m = d.data();
        final sku = s(m['sku']).toLowerCase();
        (skusOf[s(m['account'])] ??= {}).add(sku);
        if (s(m['master']).isNotEmpty) {
          linked.add('${s(m['account'])}|$sku'.toLowerCase());
        }
      }
      final bad = <String>[];
      final got = <PanelReport>[];
      for (final f in files) {
        try {
          final r = readReport(f.name, readSheets(await f.readAsBytes()));
          if (r.rows.isEmpty) {
            bad.add('${f.name}: no orders found');
            continue;
          }
          r.account = guessAccount(r.platform, r.rows, accounts, skusOf);
          got.add(r);
        } catch (e) {
          bad.add('${f.name}: could not read');
        }
      }
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _linked = linked;
        _reports
          ..clear()
          ..addAll(got);
        _bad = bad;
        _done.clear();
      });
    } catch (e) {
      if (mounted) toast(context, 'Could not open: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final unlinked = <String>{};
    try {
      while (_reports.isNotEmpty) {
        final r = _reports.first;
        final (added, updated) =
            await saveOrders(r.rows, r.account, stockFrom: ymd(_from));
        for (final row in r.rows) {
          final sku = row.sku.toLowerCase();
          if (sku.isEmpty || _linked.contains(sku)) continue;
          if (!_linked.contains('${r.account}|$sku'.toLowerCase())) {
            unlinked.add('${row.sku} (${r.account})');
          }
        }
        if (!mounted) return;
        setState(() {
          _done.add('${r.account}: $added new, $updated updated, '
              'from ${r.file}');
          _reports.removeAt(0);
        });
      }
      await runAutoStock();
      if (!mounted) return;
      setState(() {
        _done.add('Stock updated.');
        if (unlinked.isNotEmpty) {
          _done.add('Link these SKUs so their stock moves: '
              '${unlinked.take(30).join(', ')}'
              '${unlinked.length > 30 ? ' and ${unlinked.length - 30} more' : ''}');
        }
      });
    } catch (e) {
      // What is left can be saved again: nothing is counted twice.
      if (mounted) toast(context, 'Stopped: $e. Press Save again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = _reports.isNotEmpty && _reports.every((r) => r.account != '');
    return ListView(padding: const EdgeInsets.all(16), children: [
      AppCard(
        title: 'Upload panel reports',
        subtitle: 'Choose order and return reports of all your accounts '
            'together. The same order ID is never added twice. Flipkart '
            'orders and returns and Amazon orders already come by API: '
            'upload only Meesho reports, Amazon returns or old history.',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FilledButton.icon(
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.upload_file, size: 18),
              label: const Text('Choose reports')),
          if (_busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
          ],
          for (final b in _bad)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(b, style: const TextStyle(color: AppColors.red)),
            ),
        ]),
      ),
      for (final r in _reports) ...[
        const SizedBox(height: 10),
        AppCard(
          title: r.file,
          subtitle: '${r.platform.isEmpty ? 'Report' : r.platform} · '
              '${r.rows.length} rows'
              '${r.skipped == 0 ? '' : ' · ${r.skipped} skipped'}',
          child: DropdownButtonFormField<String>(
            key: ValueKey('${r.file} ${r.account}'),
            initialValue: r.account.isEmpty ? null : r.account,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Which account? *'),
            items: [
              for (final a in _accounts)
                DropdownMenuItem(value: a, child: Text(a))
            ],
            onChanged: _busy ? null : (v) => setState(() => r.account = v ?? ''),
          ),
        ),
      ],
      if (_reports.isNotEmpty) ...[
        const SizedBox(height: 10),
        AppCard(
          title: 'Stock',
          subtitle: 'New orders sent before this date do not reduce stock, '
              'because your stock count already covers them.',
          child: Wrap(spacing: 10, runSpacing: 10, children: [
            OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        final d = await showDatePicker(
                            context: context,
                            initialDate: _from,
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now());
                        if (d != null) setState(() => _from = d);
                      },
                icon: const Icon(Icons.event, size: 18),
                label: Text('Reduce stock from ${dayFmt.format(_from)}')),
            FilledButton.icon(
                onPressed: ready && !_busy ? _save : null,
                icon: const Icon(Icons.check, size: 18),
                label: const Text('Save all')),
          ]),
        ),
      ],
      if (_done.isNotEmpty) ...[
        const SizedBox(height: 10),
        AppCard(
          title: 'Result',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final l in _done)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: SelectableText(l),
              ),
          ]),
        ),
      ],
    ]);
  }
}
