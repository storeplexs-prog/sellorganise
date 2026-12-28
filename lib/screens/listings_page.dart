import 'package:flutter/material.dart';

import '../data.dart';
import '../team.dart';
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
  /// What Flipkart said last, per account, so switching back is instant.
  static final Map<String, List<Map>> _seen = {};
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
        _rows = _seen[account] ?? const [];
        _open = const [];
      }
      _account = account;
      _note = '';
      _busy = true;
    });
    try {
      final both = await Future.wait([
        col('listingMap').where('account', isEqualTo: account).get(),
        col('orders').where('account', isEqualTo: account).get(),
      ]);
      final links = both[0], orders = both[1];
      if (!mounted || account != _account) return;
      setState(() => _open = [
            for (final d in orders.docs)
              if (const {'Pending', 'Ready to ship'}
                  .contains(s(d.data()['status'])))
                d.data()
          ]);
      final r = await mailService({
        'action': 'api_fk_catalog',
        'account': account,
        'skus': [for (final d in links.docs) s(d.data()['sku'])],
      });
      if (!mounted || account != _account) return;
      if (r['ok'] != true) throw '${r['error']}';
      _rows = _seen[account] = (r['list'] as List).cast<Map>();
    } catch (e) {
      if (account == _account) _note = '$e';
    }
    // An older account's answer must not stop the spinner of the new one.
    if (mounted && account == _account) setState(() => _busy = false);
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
    if (MediaQuery.sizeOf(context).width < 700) {
      return Column(children: [for (final r in shown) _card(r)]);
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(columns: const [
        DataColumn(label: Text('Channel SKU')),
        DataColumn(label: Text('MRP'), numeric: true),
        DataColumn(label: Text('Live price'), numeric: true),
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
            DataCell(Text('${n(r['stock']).toInt()}')),
            DataCell(Text(s(r['status']))),
            DataCell(TextButton(
                onPressed: () => _price(r),
                child: const Text('Change price'))),
          ]),
      ]),
    );
  }

  Future<void> _price(Map r) async {
    await showPriceDialog(context, _account, '${r['sku']}');
    if (mounted) await _choose(_account);
  }

  /// One listing on a phone.
  Widget _card(Map r) => Container(
        decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0x14000000)))),
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ListingPhoto(_account, '${r['sku']}', size: 52),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['sku']}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                  'Price ₹${n(r['price']).toInt()} · '
                  'MRP ₹${n(r['mrp']).toInt()}',
                  style: const TextStyle(fontSize: 13)),
              Text('Stock ${n(r['stock']).toInt()} · ${s(r['status'])}',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.muted)),
              TextButton(
                  onPressed: () => _price(r),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  child: const Text('Change price')),
            ]),
          ),
        ]),
      );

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
            trailing: !canSee('Cancel orders') ? null : TextButton(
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
                    onSelected: (_) => _choose(a)),
              OutlinedButton.icon(
                  onPressed: _busy || _account.isEmpty ? null : _sync,
                  icon: const Icon(Icons.sync, size: 18),
                  label: const Text('Sync listing')),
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
