import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data.dart';
import '../otp.dart' show mailService;
import '../sync_listing.dart';
import '../ui.dart';
import '../widgets.dart';
import 'flipkart_actions.dart';
import 'return_otc.dart';

/// Everything the Flipkart API does for listings and money, account by account.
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
      _note = '';
      _busy = true;
    });
    try {
      final links =
          await col('listingMap').where('account', isEqualTo: account).get();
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
        DataColumn(label: Text('Price'), numeric: true),
        DataColumn(label: Text('Stock'), numeric: true),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('')),
      ], rows: [
        for (final r in shown)
          DataRow(cells: [
            DataCell(Text('${r['sku']}')),
            DataCell(Text('₹${n(r['mrp']).toInt()}')),
            DataCell(Text('₹${n(r['price']).toInt()}')),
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

  /// Flipkart gives settlement reports by API only to its partner companies.
  Widget _money() => Padding(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Flipkart gives the settlement report by API only to its '
              'partner companies, not to a seller\'s own app. Download it from '
              'Seller Hub → Payments.'),
          const SizedBox(height: 12),
          FilledButton.icon(
              onPressed: () => launchUrl(
                  Uri.parse('https://seller.flipkart.com/'),
                  mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Open Seller Hub')),
        ]),
      );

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
                  onPressed: () => showPickupOtc(context),
                  icon: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: const Text('Courier manifest & pickup OTP')),
            ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          for (final t in const ['Listings', 'Open orders', 'Settlement'])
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
        if (_tab == 'Settlement')
          AppCard(padding: EdgeInsets.zero, child: _money()),
      ]);
}
