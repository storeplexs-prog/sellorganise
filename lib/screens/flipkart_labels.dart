import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../labels/save.dart';
import '../otp.dart' show mailService;
import '../ui.dart';
import '../widgets.dart';

/// Pack Flipkart shipments, download their labels and mark them ready, all
/// through the seller's own Flipkart API.
class FlipkartLabelsPage extends StatefulWidget {
  const FlipkartLabelsPage({super.key});

  @override
  State<FlipkartLabelsPage> createState() => _FlipkartLabelsPageState();
}

class _FlipkartLabelsPageState extends State<FlipkartLabelsPage> {
  List<String> _accounts = const [];
  String? _account;
  List<Map<String, dynamic>> _toPack = const [], _packed = const [];
  final _picked = <String>{};
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final r = await mailService({'action': 'api_list'});
    if (!mounted) return;
    if (r['ok'] != true) {
      return setState(() {
        _busy = false;
        _error = '${r['error']}';
      });
    }
    _accounts = [
      for (final x in r['list'] as List)
        if ((x as Map)['portal'] == 'Flipkart') '${x['account']}'
    ];
    if (_accounts.isEmpty) {
      return setState(() {
        _busy = false;
        _error = 'Add your Flipkart API in Channels first.';
      });
    }
    _account = _accounts.first;
    await _load();
  }

  Future<Map<String, dynamic>> _ask(String action, [List<String>? ids]) =>
      mailService({
        'action': action,
        'account': _account,
        if (ids != null) 'shipmentIds': ids,
      });

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
      _picked.clear();
    });
    final r = await _ask('api_fk_ready');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r['ok'] != true) {
        _error = '${r['error']}';
        return;
      }
      List<Map<String, dynamic>> rows(String k) =>
          [for (final x in r[k] as List) Map<String, dynamic>.from(x as Map)];
      _toPack = rows('toPack');
      _packed = rows('packed');
    });
  }

  List<String> _chosen(List<Map<String, dynamic>> from) => [
        for (final x in from)
          if (_picked.contains(x['shipmentId'])) '${x['shipmentId']}'
      ];

  /// Runs one action and shows what Flipkart refused, if anything.
  Future<void> _change(String action, List<String> ids, String word) async {
    setState(() => _busy = true);
    final r = await _ask(action, ids);
    if (!mounted) return;
    final failed = (r['failed'] as List?) ?? const [];
    final text = r['ok'] != true
        ? '${r['error']}'
        : '${(r['done'] as List).length} $word'
            '${failed.isEmpty ? '' : '\n\nRefused:\n${failed.join('\n')}'}';
    await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Flipkart'),
              content: SingleChildScrollView(child: Text(text)),
              actions: [
                FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('OK'))
              ],
            ));
    if (mounted) await _load();
  }

  Future<void> _pack() async {
    final ids = _chosen(_toPack);
    if (!await confirm(
        context,
        'Pack ${ids.length} shipments on Flipkart? This makes their label and '
        'invoice and marks them packed.')) {
      return;
    }
    await _change('api_fk_pack', ids, 'packed. Download their labels below.');
  }

  Future<void> _download() async {
    final ids = _chosen(_packed);
    setState(() => _busy = true);
    final r = await _ask('api_fk_labels', ids);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r['ok'] != true) return toast(context, '${r['error']}');
    try {
      final bytes = base64Decode('${r['pdf']}');
      final name = 'flipkart-labels-${DateTime.now().millisecondsSinceEpoch}.pdf';
      if (kIsWeb) {
        await XFile.fromData(bytes, name: name, mimeType: 'application/pdf')
            .saveTo(name);
        if (mounted) toast(context, 'Downloaded $name');
      } else {
        final path = await saveLabelFile(name, bytes);
        if (mounted) toast(context, 'Saved: $path');
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not save the labels: $e');
    }
  }

  Widget _row(Map<String, dynamic> x, String note, {bool pick = true}) {
    final id = '${x['shipmentId']}';
    return Card(
      child: CheckboxListTile(
        controlAffinity: ListTileControlAffinity.leading,
        value: _picked.contains(id),
        onChanged: !pick || _busy
            ? null
            : (v) => setState(
                () => v == true ? _picked.add(id) : _picked.remove(id)),
        title: Text('${x['sku']}'),
        subtitle: Text([
          '${x['orderId']}',
          if ('${x['by'] ?? ''}'.isNotEmpty) 'Ship by ${x['by']}',
          if (note.isNotEmpty) note,
        ].join(' · ')),
      ),
    );
  }

  List<Widget> _section(
      String title, List<Map<String, dynamic>> rows, List<Widget> buttons,
      Widget Function(Map<String, dynamic>) row) {
    final open = [for (final x in rows) if (x['problem'] == null) x];
    return [
      const SizedBox(height: 16),
      Text('$title (${rows.length})',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        TextButton(
            onPressed: open.isEmpty || _busy
                ? null
                : () => setState(() =>
                    _picked.addAll(open.map((x) => '${x['shipmentId']}'))),
            child: const Text('Select all')),
        ...buttons,
      ]),
      if (rows.isEmpty) const Text('Nothing here.'),
      for (final x in rows) row(x),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Flipkart labels'), actions: [
          IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: _busy || _account == null ? null : _load),
        ]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (_accounts.length > 1)
            Wrap(spacing: 8, children: [
              for (final a in _accounts)
                ChoiceChip(
                    label: Text(a),
                    selected: a == _account,
                    onSelected: _busy
                        ? null
                        : (_) {
                            _account = a;
                            _load();
                          }),
            ]),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: AppColors.red))
          else if (_account != null) ...[
            ..._section(
                'To pack',
                _toPack,
                [
                  FilledButton.icon(
                      onPressed:
                          _busy || _chosen(_toPack).isEmpty ? null : _pack,
                      icon: const Icon(Icons.inventory_outlined, size: 18),
                      label: const Text('Pack and make labels')),
                ],
                (x) => _row(x, '${x['problem'] ?? ''}',
                    pick: x['problem'] == null)),
            ..._section(
                'Packed',
                _packed,
                [
                  FilledButton.icon(
                      onPressed: _busy || _chosen(_packed).isEmpty
                          ? null
                          : _download,
                      icon: const Icon(Icons.download, size: 18),
                      label: const Text('Download labels')),
                  OutlinedButton.icon(
                      onPressed: _busy || _chosen(_packed).isEmpty
                          ? null
                          : () => _change('api_fk_dispatch', _chosen(_packed),
                              'marked ready to dispatch.'),
                      icon: const Icon(Icons.local_shipping_outlined, size: 18),
                      label: const Text('Ready to dispatch')),
                ],
                (x) => _row(x, x['ready'] == true ? 'Ready to dispatch' : '')),
          ],
        ]),
      );
}
