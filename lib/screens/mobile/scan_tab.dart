import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../bulk.dart';
import '../../data.dart';
import '../../team.dart';
import '../../label_store.dart';
import '../../ims/order_logic.dart' show fromApi;
import '../../rtd.dart';
import '../../ui.dart';
import '../ops_board.dart' show isUpcoming;
import '../order_detail_page.dart';
import 'actions.dart';

/// Camera scanner: pack, hand over, receive a return or open an order.
class ScanTab extends StatefulWidget {
  const ScanTab({super.key, this.start = ScanMode.pack});
  final ScanMode start;

  @override
  State<ScanTab> createState() => _ScanTabState();
}

class _ScanTabState extends State<ScanTab> {
  final _camera = MobileScannerController();
  final _typed = TextEditingController();
  final _log = <(bool, String)>[];
  late ScanMode _mode = widget.start;
  String _last = '';
  DateTime _lastAt = DateTime(2000);
  bool _busy = false;

  @override
  void dispose() {
    _camera.dispose();
    _typed.dispose();
    super.dispose();
  }

  void _say(bool ok, String text) {
    if (!mounted) return;
    ok ? HapticFeedback.mediumImpact() : HapticFeedback.vibrate();
    setState(() => _log.insert(0, (ok, text)));
  }

  /// A barcode on a label is usually the tracking ID, so look on the saved
  /// label when no order has this ID.
  Future<List<Doc>> _find(String code) async {
    var found = await col('orders').where('orderId', isEqualTo: code).get();
    if (found.docs.isNotEmpty) return found.docs;
    found = await col('orders')
        .where('orderId', isEqualTo: code.toUpperCase())
        .get();
    if (found.docs.isNotEmpty) return found.docs;
    final label = await col('labels')
        .where('keys', arrayContains: labelKey(code))
        .limit(1)
        .get();
    if (label.docs.isEmpty) return const [];
    found = await col('orders')
        .where('orderId', isEqualTo: s(label.docs.first.data()['orderId']))
        .get();
    return found.docs;
  }

  Future<void> _handle(String raw) async {
    final code = raw.trim();
    if (code.isEmpty || _busy) return;
    // The camera sees the same barcode many times a second.
    final now = DateTime.now();
    if (code == _last && now.difference(_lastAt).inSeconds < 4) return;
    _last = code;
    _lastAt = now;
    _busy = true;
    try {
      if (_mode == ScanMode.find) {
        await _camera.stop();
        if (!mounted) return;
        await Navigator.push(context,
            MaterialPageRoute(builder: (_) => OrderDetailPage(code)));
        if (mounted) await _camera.start();
        return;
      }
      final docs = await _find(code);
      var done = 0;
      var toPanel = [
        if (_mode == ScanMode.pack)
          for (final d in docs)
            if (scanAsksPanel(d.data())) d
      ];
      if (toPanel.isNotEmpty) {
        // Ready to dispatch on the panel first; the app only follows.
        final rtd = await readyOnPanel([for (final d in toPanel) d.data()]);
        final ok = [
          for (final d in toPanel)
            if (rtd.ready.contains(s(d.data()['orderId']))) d
        ];
        for (final d in ok) {
          await d.reference.update(stamped(
              {'status': 'Ready to ship', 'manifest': today()}));
        }
        final id = s(toPanel.first.data()['orderId']);
        if (ok.isEmpty) {
          _say(false, '$id not ready: ${rtd.why[id] ?? 'try again'}');
        } else if (s(ok.first.data()['account']).startsWith('Flipkart')) {
          _say(true, 'Ready to dispatch on Flipkart: $id');
        } else {
          _say(true,
              'Packed: $id. Mark it ready on the seller panel as well.');
        }
        return;
      }
      for (final d in docs) {
        final change = scanChange(_mode, d.data());
        if (change == null) continue;
        await d.reference.update(stamped(change));
        done++;
      }
      if (done > 0) {
        _say(true, '${_done[_mode]}: ${s(docs.first.data()['orderId'])}');
      } else if (docs.isEmpty) {
        _say(false, 'Not found: $code');
      } else if (_mode == ScanMode.pack &&
          docs.any((d) => isUpcoming(d.data(), DateTime.now()))) {
        _say(false, 'Upcoming order, cannot be packed yet: $code');
      } else if (_mode == ScanMode.handover &&
          docs.any((d) => fromApi(d.data()))) {
        _say(false,
            'No need to scan: the marketplace marks it shipped after pickup.');
      } else {
        _say(false,
            'Already ${s(docs.first.data()['status']).toLowerCase()}: $code');
      }
    } catch (e) {
      _say(false, 'Could not save: $e');
    } finally {
      _busy = false;
    }
  }

  static const _done = {
    ScanMode.pack: 'Packed',
    ScanMode.handover: 'Handed over',
    ScanMode.receive: 'Return received',
  };

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Wrap(spacing: 8, children: [
            for (final (mode, name) in const [
              (ScanMode.pack, 'Pack'),
              (ScanMode.handover, 'Hand over'),
              (ScanMode.receive, 'Return'),
              (ScanMode.find, 'Find'),
            ])
              if (mode != ScanMode.receive || canSee('Returns'))
              ChoiceChip(
                label: Text(name),
                selected: _mode == mode,
                onSelected: (_) => setState(() {
                  _mode = mode;
                  _last = '';
                }),
              ),
          ]),
        ),
        Expanded(
          flex: 3,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Stack(fit: StackFit.expand, children: [
                MobileScanner(
                  controller: _camera,
                  onDetect: (c) =>
                      _handle(c.barcodes.firstOrNull?.rawValue ?? ''),
                ),
                Center(
                  child: IgnorePointer(
                    child: Container(
                      width: 260,
                      height: 130,
                      decoration: BoxDecoration(
                          border: Border.all(color: Colors.white, width: 2),
                          borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
                Positioned(
                  right: 8,
                  top: 8,
                  child: IconButton.filledTonal(
                      tooltip: 'Torch',
                      onPressed: _camera.toggleTorch,
                      icon: const Icon(Icons.flashlight_on_outlined)),
                ),
              ]),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TextField(
            controller: _typed,
            onSubmitted: (v) {
              _typed.clear();
              _last = '';
              _handle(v);
            },
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.keyboard_outlined),
                hintText: 'Or type order / tracking ID'),
          ),
        ),
        Expanded(
          flex: 2,
          child: ListView(children: [
            for (final (ok, text) in _log.take(20))
              ListTile(
                  dense: true,
                  leading: Icon(ok ? Icons.check_circle : Icons.error,
                      color: ok ? AppColors.green : AppColors.red),
                  title: Text(text)),
          ]),
        ),
      ]);
}
