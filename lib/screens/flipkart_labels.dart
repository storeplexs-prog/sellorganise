import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/logic.dart';
import '../ims/store.dart' show saveMaster;
import '../label_docs.dart';
import '../label_store.dart' show markLabelled;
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
  // Order ID -> when its label was downloaded.
  var _taken = <String, num>{};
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
        _error = '${r['error']}'.contains('not in Approved state')
            ? 'Flipkart has not approved the API of $_account yet. Its '
                'orders and labels come here once Flipkart approves it.'
            : '${r['error']}';
        return;
      }
      List<Map<String, dynamic>> rows(String k) =>
          [for (final x in r[k] as List) Map<String, dynamic>.from(x as Map)];
      _toPack = rows('toPack');
      _packed = rows('packed');
    });
    await _marks();
  }

  Future<void> _marks() async {
    final ids = {for (final x in _packed) '${x['orderId']}'}.toList();
    final taken = <String, num>{};
    try {
      for (var i = 0; i < ids.length; i += 30) {
        final got = await col('orders')
            .where('orderId', whereIn: ids.skip(i).take(30).toList())
            .get();
        for (final d in got.docs) {
          final at = d.data()['labelAt'];
          if (at is num) taken[s(d.data()['orderId'])] = at;
        }
      }
    } catch (e) {
      debugPrint('Label marks: $e');
      return;
    }
    if (mounted) setState(() => _taken = taken);
  }

  /// Size, weight and GST that Flipkart needs, filled right here.
  Future<void> _fill(Map<String, dynamic> x) async {
    final sku = s(x['sku']).trim();
    try {
      final masters = {
        for (final d in (await col('masterSkus').get()).docs)
          s(d.data()['code']).isEmpty ? d.id : s(d.data()['code']): d.data()
      };
      var code = '';
      for (final d in (await col('listingMap').get()).docs) {
        final m = d.data();
        if (s(m['account']) == _account &&
            s(m['sku']).toLowerCase() == sku.toLowerCase()) {
          code = s(m['master']);
        }
      }
      code = findCode(code.isEmpty ? sku : code, masters.keys) ?? '';
      if (!mounted) return;
      if (code.isEmpty) {
        return toast(context, 'First link $sku to a Master SKU');
      }
      final old = Map<String, dynamic>.from(
          (masters[code]!['info'] as Map?) ?? const {});
      final gst = {
        for (final d in (await col('categories').get()).docs)
          s(d.data()['name']): d.data()['gst']
      };
      final category = s(masters[code]!['category']);
      if (!mounted) return;
      const sizes = {
        'length': 'Length (cm)',
        'breadth': 'Breadth (cm)',
        'height': 'Height (cm)',
        'weight': 'Weight (kg)',
      };
      final out = await showRecordForm(context,
          title: code,
          fields: [
            for (final e in sizes.entries)
              FieldSpec(e.key, e.value,
                  type: FieldType.number, required: true),
            const FieldSpec('category', 'Product category', required: true),
            const FieldSpec('gst', 'GST %',
                type: FieldType.number, required: true),
          ],
          initial: {
            for (final k in sizes.keys) k: old[k],
            'category': category,
            'gst': gst[category],
          });
      if (out == null || !mounted) return;
      final cat = s(out['category']).trim().replaceAll('/', '-');
      if (sizes.keys.any((k) => n(out[k]) <= 0) ||
          cat.isEmpty ||
          s(out['gst']).isEmpty) {
        return toast(context, 'Fill every box with a correct number');
      }
      await col('categories')
          .doc(cat)
          .set({'name': cat, 'gst': n(out['gst'])}, SetOptions(merge: true));
      await saveMaster(code, {
        'category': cat,
        'info': {...old, for (final k in sizes.keys) k: s(out[k])},
      });
      if (mounted) await _load();
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    }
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

  /// Labels come cropped and sorted; invoices are their own file.
  Future<void> _download({bool invoices = false, String? only}) async {
    var ids = only == null ? _chosen(_packed) : [only];
    String orderOf(String shipment) => '${_packed.firstWhere((x) => '${x['shipmentId']}' == shipment)['orderId']}';
    if (!invoices) {
      final chosen = await guardReprint(context,
          [for (final id in ids) {'orderId': orderOf(id), 'shipment': id}]);
      if (chosen == null || chosen.isEmpty || !mounted) return;
      ids = [for (final x in chosen) '${x['shipment']}'];
    }
    setState(() => _busy = true);
    final r = await _ask('api_fk_labels', ids);
    if (!mounted) return;
    if (r['ok'] != true) {
      setState(() => _busy = false);
      return toast(context, '${r['error']}');
    }
    try {
      final (label, invoice, ok) =
          await croppedLabels([base64Decode('${r['pdf']}')]);
      if (!mounted) return;
      final file = invoices && ok ? invoice : label;
      if (file == null) {
        toast(context, 'No invoice in these files');
      } else if (invoices ||
          await previewPdf(context, 'Preview: ${ids.length} labels', file)) {
        if (!mounted) return;
        await savePdf(
            context,
            'flipkart-${invoices && ok ? 'invoices' : 'labels'}-'
            '${DateTime.now().millisecondsSinceEpoch}.pdf',
            file);
        if (!invoices) {
          await markLabelled([for (final id in ids) orderOf(id)]);
          await _marks();
        }
        if (mounted && !ok) {
          toast(context, 'Could not crop: saved as Flipkart sent it');
        }
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not save the file: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _row(Map<String, dynamic> x, String note,
      {bool pick = true, bool single = false}) {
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
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text([
            '${x['orderId']}',
            if ('${x['by'] ?? ''}'.isNotEmpty) 'Ship by ${x['by']}',
            if (note.isNotEmpty) note,
          ].join(' · ')),
          // Only packed shipments have a label to take.
          if (single) LabelMark(_taken['${x['orderId']}']),
        ]),
        secondary: note.startsWith('Add ')
            ? OutlinedButton(
                onPressed: _busy ? null : () => _fill(x),
                child: const Text('Fill size & GST'))
            : single
                ? IconButton.filledTonal(
                    tooltip: 'Download this label',
                    onPressed: _busy ? null : () => _download(only: id),
                    icon: const Icon(Icons.download_rounded))
                : null,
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
                          : () => _download(),
                      icon: const Icon(Icons.download, size: 18),
                      label: Text(_chosen(_packed).isEmpty
                          ? 'Download labels'
                          : 'Download ${_chosen(_packed).length} labels')),
                  OutlinedButton.icon(
                      onPressed: _busy || _chosen(_packed).isEmpty
                          ? null
                          : () => _download(invoices: true),
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: const Text('Download invoices')),
                  OutlinedButton.icon(
                      onPressed: _busy || _chosen(_packed).isEmpty
                          ? null
                          : () => _change('api_fk_dispatch', _chosen(_packed),
                              'marked ready to dispatch.'),
                      icon: const Icon(Icons.local_shipping_outlined, size: 18),
                      label: const Text('Ready to dispatch')),
                ],
                (x) => _row(x, x['ready'] == true ? 'Ready to dispatch' : '',
                    single: true)),
          ],
        ]),
      );
}
