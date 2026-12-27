import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../ims/settlement.dart';
import '../ims/store.dart';
import '../ims/xlsx.dart';
import '../otp.dart' show mailService;
import '../sync_listing.dart';
import '../ui.dart';
import '../widgets.dart';
import 'flipkart_actions.dart';
import '../listing_photo.dart';

/// Flipkart listings, prices and open orders, account by account.
class ListingsPage extends StatefulWidget {
  const ListingsPage({super.key});

  @override
  State<ListingsPage> createState() => _ListingsPageState();
}

class _ListingsPageState extends State<ListingsPage> {
  List<String> _accounts = const [];
  String _account = '';
  String _tab = 'Listings';
  String _find = '';
  List<Map> _rows = const [];
  List<Map<String, dynamic>> _open = const [];
  bool _busy = true;
  String _note = '';
  /// SKU (lower case) -> its listingMap document.
  var _links = <String, Doc>{};

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final r = await mailService({'action': 'api_list'});
      if (r['ok'] != true) throw '${r['error']}';
      _accounts = [
        for (final a in r['list'] as List)
          if (s((a as Map)['portal']) == 'Flipkart') s(a['account'])
      ];
      if (_accounts.isEmpty) throw 'Add your Flipkart API in Channels.';
      await _choose(_accounts.first);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _note = '$e';
        });
      }
    }
  }

  Future<void> _choose(String account) async {
    setState(() {
      // Reading the same account again keeps the table on screen.
      if (account != _account) {
        _rows = const [];
        _open = const [];
      }
      _account = account;
      _links = {};
      _note = '';
      _busy = true;
    });
    try {
      final links =
          await col('listingMap').where('account', isEqualTo: account).get();
      _links = {for (final d in links.docs) s(d.data()['sku']).toLowerCase(): d};
      final orders =
          await col('orders').where('account', isEqualTo: account).get();
      final r = await mailService({
        'action': 'api_fk_catalog',
        'account': account,
        'skus': [for (final d in links.docs) s(d.data()['sku'])],
      });
      if (!mounted || account != _account) return;
      _open = [
        for (final d in orders.docs)
          if (const {'Pending', 'Ready to ship'}
              .contains(s(d.data()['status'])))
            d.data()
      ];
      if (r['ok'] != true) throw '${r['error']}';
      _rows = (r['list'] as List).cast<Map>();
    } catch (e) {
      _note = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _sync() async {
    setState(() => _busy = true);
    var line = '';
    try {
      line = await syncListings(_account);
    } catch (e) {
      line = 'Could not sync: $e';
    }
    if (!mounted) return;
    toast(context, line);
    await _choose(_account);
  }

  /// Keeps the settlement of each SKU from Flipkart's listing file.
  Future<void> _settlementFile() async {
    final f = await pickSheet();
    if (f == null || !mounted) return;
    final account = _account;
    setState(() => _busy = true);
    var line = '';
    try {
      final got = readSettlement(readSheets(f.$2));
      if (got.isEmpty) {
        line = 'This file has no "Bank Settlement" column. Download the '
            'listing file from Flipkart.';
      } else {
        final writes = {
          for (final e in got.entries)
            if (_links[e.key] != null)
              _links[e.key]!.reference: <String, dynamic>{
                'settlement': e.value.$1,
                'settlementFor': e.value.$2,
              }
        };
        await mergeDocs(writes);
        line = 'Settlement saved for ${writes.length} SKUs'
            '${got.length > writes.length ? ', ${got.length - writes.length} not in the app (press Sync listing)' : ''}.';
      }
    } catch (e) {
      line = 'Could not read the file: $e';
    }
    if (!mounted) return;
    toast(context, line);
    await _choose(account);
  }

  /// The settlement cell; marked when the price changed after the file.
  Widget _settlement(Map r) {
    final m = _links['${r['sku']}'.toLowerCase()]?.data();
    if (m == null || m['settlement'] == null) return const Text('–');
    final was = m['settlementFor'];
    final old = was != null && n(was) != n(r['price']);
    final money = '₹${n(m['settlement'])}';
    return old
        ? Tooltip(
            message: 'From the file, when the price was ₹${n(was)}. '
                'Upload a new listing file.',
            child: Text('$money (old)',
                style: const TextStyle(color: AppColors.muted)))
        : Text(money, style: const TextStyle(fontWeight: FontWeight.w800));
  }

  Widget _listings() {
    final shown = [
      for (final r in _rows)
        if ('${r['sku']} ${r['title']}'.toLowerCase().contains(_find)) r
    ];
    if (shown.isEmpty) {
      return Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_busy ? 'Asking Flipkart…' : 'No listing here.'));
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(columns: const [
        DataColumn(label: Text('Channel SKU')),
        DataColumn(label: Text('MRP'), numeric: true),
        DataColumn(label: Text('Live price'), numeric: true),
        DataColumn(label: Text('Settlement'), numeric: true),
        DataColumn(label: Text('Stock'), numeric: true),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('')),
      ], rows: [
        for (final r in shown)
          DataRow(cells: [
            DataCell(Row(children: [
              ListingPhoto(_account, '${r['sku']}'),
              const SizedBox(width: 10),
              Text('${r['sku']}'),
            ])),
            DataCell(Text('₹${n(r['mrp']).toInt()}')),
            DataCell(Text('₹${n(r['price']).toInt()}')),
            DataCell(_settlement(r)),
            DataCell(Text('${n(r['stock']).toInt()}')),
            DataCell(Text(s(r['status']))),
            DataCell(TextButton(
                onPressed: () async {
                  await showPriceDialog(context, _account, '${r['sku']}');
                  if (mounted) await _choose(_account);
                },
                child: const Text('Change price'))),
          ]),
      ]),
    );
  }

  Widget _orders() => Column(children: [
        if (_open.isEmpty)
          const Padding(
              padding: EdgeInsets.all(24), child: Text('No open order.')),
        for (final o in _open)
          ListTile(
            leading: ListingPhoto(_account, s(o['sku'])),
            title: Text(s(o['orderId'])),
            subtitle: Text('${s(o['sku'])} × ${n(o['qty']).toInt()} · '
                '${s(o['status'])}'),
            trailing: TextButton(
                onPressed: () =>
                    cancelOnFlipkart(context, _account, s(o['orderId'])),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: const Text('Cancel order')),
          ),
      ]);

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final a in _accounts)
                ChoiceChip(
                    label: Text(a),
                    selected: a == _account,
                    onSelected: _busy ? null : (_) => _choose(a)),
              OutlinedButton.icon(
                  onPressed: _busy || _account.isEmpty ? null : _sync,
                  icon: const Icon(Icons.sync, size: 18),
                  label: const Text('Sync listing')),
              OutlinedButton.icon(
                  onPressed:
                      _busy || _account.isEmpty ? null : _settlementFile,
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: const Text('Settlement file')),
            ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          for (final t in const ['Listings', 'Open orders'])
            ChoiceChip(
                label: Text(t),
                selected: t == _tab,
                onSelected: (_) => setState(() => _tab = t)),
        ]),
        if (_busy) const LinearProgressIndicator(),
        if (_note.isNotEmpty)
          Padding(
              padding: const EdgeInsets.all(8), child: SelectableText(_note)),
        const SizedBox(height: 8),
        if (_tab == 'Listings') ...[
          TextField(
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search), hintText: 'Find SKU'),
              onChanged: (v) =>
                  setState(() => _find = v.trim().toLowerCase())),
          AppCard(padding: EdgeInsets.zero, child: _listings()),
        ],
        if (_tab == 'Open orders')
          AppCard(padding: EdgeInsets.zero, child: _orders()),
      ]);
}
