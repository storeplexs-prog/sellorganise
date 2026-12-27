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

/// The camera that is already on when a scan page opens. Empty on PC and web.
Widget inlineCamera(FutureOr<void> Function(String code) onCode) => !hasCamera
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SizedBox(
          height: 210,
          width: double.infinity,
          child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: _ScanCamera(onCode: onCode)),
        ),
      );

/// The live camera with its torch button.
class _ScanCamera extends StatefulWidget {
  const _ScanCamera({required this.onCode});
  final FutureOr<void> Function(String code) onCode;

  @override
  State<_ScanCamera> createState() => _ScanCameraState();
}

class _ScanCameraState extends State<_ScanCamera> {
  final _camera = MobileScannerController();
  String _last = '';
  DateTime _seen = DateTime(2000);
  bool _busy = false;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  Future<void> _found(String raw) async {
    final code = raw.trim();
    if (code.isEmpty || _busy) return;
    // The same barcode counts again only after it has left the camera, so
    // one unit held in front is not counted twice.
    final now = DateTime.now();
    final still =
        code == _last && now.difference(_seen).inMilliseconds < 1500;
    _last = code;
    _seen = now;
    if (still) return;
    HapticFeedback.mediumImpact();
    _busy = true;
    try {
      await widget.onCode(code);
    } finally {
      _busy = false;
      _seen = DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        MobileScanner(
          controller: _camera,
          onDetect: (c) => _found(c.barcodes.firstOrNull?.rawValue ?? ''),
        ),
        Positioned(
          right: 8,
          top: 8,
          child: IconButton.filledTonal(
              tooltip: 'Torch',
              onPressed: _camera.toggleTorch,
              icon: const Icon(Icons.flashlight_on_outlined)),
        ),
      ]);
}

/// Full screen, for a box that wants one code (search) or a few (a list).
class _CameraScanPage extends StatefulWidget {
  const _CameraScanPage({this.onCode, this.status});

  /// Null: hand the first code back and close.
  final FutureOr<void> Function(String code)? onCode;
  final String Function()? status;

  @override
  State<_CameraScanPage> createState() => _CameraScanPageState();
}

class _CameraScanPageState extends State<_CameraScanPage> {
  String _last = '';
  bool _closed = false;

  Future<void> _found(String code) async {
    if (_closed) return;
    if (widget.onCode == null) {
      _closed = true;
      return Navigator.pop(context, code);
    }
    _last = code;
    await widget.onCode!(code);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.status?.call() ??
        (_last.isEmpty ? 'Point at the barcode' : 'Scanned $_last');
    return Scaffold(
      appBar: AppBar(title: const Text('Scan')),
      body: Column(children: [
        Expanded(child: _ScanCamera(onCode: _found)),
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
