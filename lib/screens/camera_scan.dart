import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// The camera scans only in the phone app; a PC has its own barcode gun.
bool get hasCamera =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// The camera button inside a scan box, or null on PC and web. [once] closes
/// the camera after the first code; otherwise it stays open for the next one.
Widget? cameraButton(
    BuildContext context, FutureOr<void> Function(String code) onCode,
    {bool once = false, String Function()? status}) {
  if (!hasCamera) return null;
  return IconButton(
    tooltip: 'Scan with camera',
    icon: const Icon(Icons.photo_camera_outlined),
    onPressed: () async {
      final code = await Navigator.push<String>(
          context,
          MaterialPageRoute(
              builder: (_) => _CameraScanPage(
                  onCode: once ? null : onCode, status: status)));
      if (code != null) await onCode(code);
    },
  );
}

class _CameraScanPage extends StatefulWidget {
  const _CameraScanPage({this.onCode, this.status});

  /// Null: hand the first code back and close.
  final FutureOr<void> Function(String code)? onCode;
  final String Function()? status;

  @override
  State<_CameraScanPage> createState() => _CameraScanPageState();
}

class _CameraScanPageState extends State<_CameraScanPage> {
  final _camera = MobileScannerController();
  String _last = '';
  DateTime _seen = DateTime(2000);
  bool _busy = false, _closed = false;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  Future<void> _found(String raw) async {
    final code = raw.trim();
    if (code.isEmpty || _busy || _closed) return;
    // The same barcode counts again only after it has left the camera, so
    // one unit held in front is not counted twice.
    final now = DateTime.now();
    final still =
        code == _last && now.difference(_seen).inMilliseconds < 1500;
    _last = code;
    _seen = now;
    if (still) return;
    HapticFeedback.mediumImpact();
    if (widget.onCode == null) {
      _closed = true;
      return Navigator.pop(context, code);
    }
    _busy = true;
    try {
      await widget.onCode!(code);
    } finally {
      _busy = false;
      _seen = DateTime.now();
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.status?.call() ??
        (_last.isEmpty ? 'Point at the barcode' : 'Scanned $_last');
    return Scaffold(
      appBar: AppBar(title: const Text('Scan'), actions: [
        IconButton(
            tooltip: 'Torch',
            onPressed: _camera.toggleTorch,
            icon: const Icon(Icons.flashlight_on_outlined)),
      ]),
      body: Column(children: [
        Expanded(
          child: MobileScanner(
            controller: _camera,
            onDetect: (c) => _found(c.barcodes.firstOrNull?.rawValue ?? ''),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(text.isEmpty ? 'Point at the barcode' : text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Done')),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
