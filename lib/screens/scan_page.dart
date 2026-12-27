import 'package:flutter/material.dart';

import '../ims/order_logic.dart' show fromApi;
import '../bulk.dart';
import '../data.dart';
import '../ims/files.dart';
import '../ims/logic.dart';
import '../popup.dart';
import '../ui.dart';
import '../widgets.dart';
import 'ops_board.dart' show isUpcoming;
import 'camera_scan.dart';

/// Scan an order ID to pack it. With [verify], the barcode of every unit is
/// scanned too, so a wrong item cannot be sent.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key, required this.verify});
  final bool verify;

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  List<Doc> _order = const [];
  /// Units of each order line already scanned.
  final _scanned = <String, int>{};
  Map<String, Msku> _masters = const {};
  Map<String, String> _links = const {};
  final _log = <(bool, String)>[];
  String _portal = '';
  int _verified = 0, _mismatch = 0;
  num _units = 0;

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _say(bool ok, String text) {
    setState(() => _log.insert(0, (ok, text)));
    if (widget.verify) showPopup(context, text, wrong: !ok);
  }

  Future<void> _readMasters() async {
    final masters = await col('masterSkus').get();
    final links = await col('listingMap').get();
    _masters = {
      for (final d in masters.docs) d.id: Msku.fromMap(d.id, d.data())
    };
    _links = {
      for (final d in links.docs)
        if (s(d.data()['master']).isNotEmpty)
          '${s(d.data()['account'])}|${s(d.data()['sku'])}'.toLowerCase():
              s(d.data()['master'])
    };
  }

  /// The master SKU of an order line, null when it is not linked.
  Msku? _master(Doc d) {
    final sku = s(d.data()['sku']).trim();
    final code = _links['${s(d.data()['account'])}|$sku'.toLowerCase()] ??
        findCode(sku, _masters.keys);
    return code == null ? null : _masters[code];
  }

  int _need(Doc d) => n(d.data()['qty']) <= 0 ? 1 : n(d.data()['qty']).toInt();

  Future<void> _pack(List<Doc> docs) async {
    final id = s(docs.first.data()['orderId']);
    await writeMany(docs.map((d) => d.reference), {
      if (!fromApi(docs.first.data())) 'status': 'Ready to ship',
      if (widget.verify) 'verified': true,
      if (widget.verify) 'verifiedAt': DateTime.now().millisecondsSinceEpoch,
    });
    if (!mounted) return;
    setState(() {
      _order = const [];
      _scanned.clear();
      if (widget.verify) {
        _verified++;
        _units += docs.fold<num>(0, (a, d) => a + n(d.data()['qty']));
      }
    });
    _say(true, widget.verify ? 'Pack verified: $id' : 'Packed $id');
  }

  Future<void> _scan(String raw) async {
    final code = raw.trim();
    _code.clear();
    _focus.requestFocus();
    if (code.isEmpty) return;
    if (_order.isNotEmpty) {
      final key = normKey(code);
      final hit = [
        for (final d in _order)
          if ((_scanned[d.id] ?? 0) < _need(d) &&
              (normKey(_master(d)?.code ?? '') == key ||
                  normKey(s(d.data()['sku'])) == key))
            d
      ];
      if (hit.isEmpty) {
        _mismatch++;
        return _say(false, 'Wrong item: $code');
      }
      final d = hit.first;
      setState(() => _scanned[d.id] = (_scanned[d.id] ?? 0) + 1);
      if (_order.every((x) => (_scanned[x.id] ?? 0) >= _need(x))) {
        await _pack(_order);
      }
      return;
    }
    var found =
        await col('orders').where('orderId', isEqualTo: code).limit(50).get();
    // Order IDs are in capitals; typing may not be.
    if (found.docs.isEmpty) {
      found = await col('orders')
          .where('orderId', isEqualTo: code.toUpperCase())
          .limit(50)
          .get();
    }
    // A parcel's tracking ID works as well as the order ID.
    if (found.docs.isEmpty) {
      found = await col('orders')
          .where('tracking', isEqualTo: code)
          .limit(50)
          .get();
    }
    final waiting = [
      for (final d in found.docs)
        if (((s(d.data()['status']) == 'Pending' &&
                    !isUpcoming(d.data(), DateTime.now())) ||
                // Already packed on the panel, not yet checked here.
                (widget.verify &&
                    s(d.data()['status']) == 'Ready to ship' &&
                    d.data()['verified'] != true)) &&
            (_portal.isEmpty || s(d.data()['account']).startsWith(_portal)))
          d
    ];
    if (!mounted) return;
    if (waiting.isEmpty) {
      return _say(false, 'No order waiting to be packed with ID $code');
    }
    if (!widget.verify) return _pack(waiting);
    await _readMasters();
    if (!mounted) return;
    setState(() {
      _order = waiting;
      _scanned.clear();
    });
  }

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(20), children: [
        if (widget.verify) ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (label, value) in [
              ('Orders verified', '$_verified'),
              ('Mismatches caught', '$_mismatch'),
              ('Units verified', '${_units.toInt()}'),
            ])
              StatCard(label: label, value: value, width: 180),
          ]),
          const SizedBox(height: 12),
        ] else ...[
          DropdownButtonFormField<String>(
            value: _portal,
            decoration: const InputDecoration(labelText: 'Portal'),
            items: [
              for (final p in const [
                '', 'Flipkart', 'Meesho', 'Amazon', 'Myntra'
              ])
                DropdownMenuItem(
                    value: p, child: Text(p.isEmpty ? 'All portals' : p))
            ],
            onChanged: (v) => setState(() => _portal = v ?? ''),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _code,
          focusNode: _focus,
          autofocus: true,
          onSubmitted: _scan,
          decoration: InputDecoration(
              suffixIcon: cameraButton(context, _scan, status: () {
                final last = _log.isEmpty ? '' : _log.first.$2;
                if (_order.isEmpty) return last;
                final need = _order.fold<int>(0, (a, d) => a + _need(d));
                final got =
                    _scanned.values.fold<int>(0, (a, v) => a + v);
                return 'Now scan the items: $got of $need';
              }),
              prefixIcon: const Icon(Icons.qr_code_scanner),
              hintText: _order.isEmpty
                  ? 'Scan or type the tracking ID or order ID, then press Enter'
                  : 'Now scan the master SKU barcode of each unit'),
        ),
        if (_order.isNotEmpty)
          AppCard(
            title: 'Order ${s(_order.first.data()['orderId'])}',
            trailing: TextButton(
                onPressed: () => setState(() {
                      _order = const [];
                      _scanned.clear();
                    }),
                child: const Text('Cancel')),
            child: Column(children: [
              for (final d in _order)
                ListTile(
                  leading: Icon(
                      (_scanned[d.id] ?? 0) >= _need(d)
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: (_scanned[d.id] ?? 0) >= _need(d)
                          ? AppColors.green
                          : AppColors.muted),
                  title: Text(_master(d)?.code ?? s(d.data()['sku']),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text([
                    if (_master(d) != null) _master(d)!.contents,
                    'Channel SKU: ${s(d.data()['sku'])}',
                  ].where((x) => x.isNotEmpty).join('\n')),
                  trailing: Text('${_scanned[d.id] ?? 0} of ${_need(d)}'),
                ),
            ]),
          ),
        const SizedBox(height: 12),
        for (final (ok, text) in _log.take(30))
          ListTile(
              dense: true,
              leading: Icon(ok ? Icons.check_circle : Icons.error,
                  color: ok ? AppColors.green : AppColors.red),
              title: Text(text)),
        if (_log.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
                onPressed: () => giveSheet(context, 'scan-log.xlsx', [
                      ['Result', 'Details'],
                      for (final (ok, text) in _log)
                        [ok ? 'OK' : 'Problem', text],
                    ]),
                icon: const Icon(Icons.download, size: 18),
                label: const Text('Export log')),
          ),
      ]);
}
