import 'package:flutter/material.dart';

import '../bulk.dart';
import '../data.dart';
import '../ims/files.dart';
import '../ims/logic.dart';
import '../ui.dart';
import '../widgets.dart';

/// Scan an order ID to pack it. With [verify], each SKU is scanned too, so a
/// wrong item cannot be packed.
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
  final _checked = <String>{};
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

  void _say(bool ok, String text) => setState(() => _log.insert(0, (ok, text)));

  Future<void> _pack(List<Doc> docs) async {
    final id = s(docs.first.data()['orderId']);
    await writeMany(docs.map((d) => d.reference),
        {'status': 'Ready to ship', if (widget.verify) 'verified': true});
    if (!mounted) return;
    setState(() {
      _order = const [];
      _checked.clear();
      if (widget.verify) {
        _verified++;
        _units += docs.fold<num>(0, (a, d) => a + n(d.data()['qty']));
      }
    });
    _say(true, 'Packed $id');
  }

  Future<void> _scan(String raw) async {
    final code = raw.trim();
    _code.clear();
    _focus.requestFocus();
    if (code.isEmpty) return;
    if (_order.isNotEmpty) {
      final hit = [
        for (final d in _order)
          if (!_checked.contains(d.id) &&
              normKey(s(d.data()['sku'])) == normKey(code))
            d
      ];
      if (hit.isEmpty) {
        _mismatch++;
        return _say(false, 'Wrong item: $code');
      }
      setState(() => _checked.add(hit.first.id));
      if (_checked.length == _order.length) await _pack(_order);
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
        if (s(d.data()['status']) == 'Pending' &&
            (_portal.isEmpty || s(d.data()['account']).startsWith(_portal)))
          d
    ];
    if (!mounted) return;
    if (waiting.isEmpty) {
      return _say(false, 'No order waiting to be packed with ID $code');
    }
    if (!widget.verify) return _pack(waiting);
    setState(() {
      _order = waiting;
      _checked.clear();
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
              prefixIcon: const Icon(Icons.qr_code_scanner),
              hintText: _order.isEmpty
                  ? 'Scan or type the order ID, then press Enter'
                  : 'Now scan each SKU'),
        ),
        if (_order.isNotEmpty)
          AppCard(
            title: 'Order ${s(_order.first.data()['orderId'])}',
            trailing: TextButton(
                onPressed: () => setState(() {
                      _order = const [];
                      _checked.clear();
                    }),
                child: const Text('Cancel')),
            child: Column(children: [
              for (final d in _order)
                ListTile(
                  leading: Icon(
                      _checked.contains(d.id)
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: _checked.contains(d.id)
                          ? AppColors.green
                          : AppColors.muted),
                  title: Text(s(d.data()['sku'])),
                  trailing:
                      Text('× ${n(d.data()['qty']).toStringAsFixed(0)}'),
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
