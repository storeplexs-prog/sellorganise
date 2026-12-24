import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'update/installer.dart';

/// Build number baked in at build time (--dart-define=BUILD=...).
const int appBuild = int.fromEnvironment('BUILD', defaultValue: 0);

const _versionUrl = 'https://app.sellorganise.online/version.json';
const _releases = 'https://github.com/storeplexs-prog/sellorganise/releases';

/// The exact installer for that build (not "latest"), so the app never
/// re-installs an older copy and asks again.
String _installerUrl(int build) {
  final file = defaultTargetPlatform == TargetPlatform.android
      ? 'SellOrganise.apk'
      : 'SellOrganise-Setup.exe';
  return '$_releases/download/v1.0.$build/$file';
}

/// Newest build already offered, and whether the popup is open now.
int _offered = 0;
bool _open = false;

/// Looks for a new build now, every 3 minutes and when the app comes back to
/// the front. Call the returned function to stop.
VoidCallback watchForUpdates(BuildContext context) {
  if (appBuild == 0) return () {};
  void check() {
    if (context.mounted) checkForUpdate(context);
  }

  final timer = Timer.periodic(const Duration(minutes: 3), (_) => check());
  final life = AppLifecycleListener(onResume: check);
  check();
  return () {
    timer.cancel();
    life.dispose();
  };
}

/// If a newer build exists, shows an "Update now" popup. Phone and PC download
/// and install it; the web page reloads itself.
Future<void> checkForUpdate(BuildContext context) async {
  if (appBuild == 0 || _open) return;
  num latest;
  try {
    final r = await http
        .get(Uri.parse('$_versionUrl?t=${DateTime.now().millisecondsSinceEpoch}'))
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return;
    final b = (jsonDecode(r.body) as Map)['build'];
    if (b is! num) return;
    latest = b;
  } catch (_) {
    return; // No internet: try next time.
  }
  if (latest <= appBuild || latest <= _offered || _open || !context.mounted) {
    return;
  }
  _offered = latest.toInt();
  _open = true;

  final url = _installerUrl(latest.toInt());
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _UpdateDialog(url: url, latest: latest.toInt()),
  );
  _open = false;
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.url, required this.latest});
  final String url;
  final int latest;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  double? _progress;
  String? _error;

  Future<void> _update() async {
    if (kIsWeb) {
      await launchUrl(Uri.base, webOnlyWindowName: '_self');
      return;
    }
    setState(() {
      _progress = 0;
      _error = null;
    });
    try {
      await downloadAndInstall(widget.url, (p) {
        if (mounted) setState(() => _progress = p);
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _progress = null;
          _error = 'Could not update: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _progress != null;
    return AlertDialog(
      icon: const Icon(Icons.system_update_alt, size: 36),
      title: const Text('New version ready'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('SellOrganise update ${widget.latest} is ready. '
            'Update now to get the latest features and fixes.'),
        if (busy) ...[
          const SizedBox(height: 16),
          LinearProgressIndicator(value: _progress == 0 ? null : _progress),
          const SizedBox(height: 6),
          Text('Downloading… ${((_progress ?? 0) * 100).toStringAsFixed(0)}%'),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Colors.red)),
        ],
      ]),
      actions: [
        if (!busy)
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Later')),
        FilledButton(
          onPressed: busy ? null : _update,
          child: const Text('Update now'),
        ),
      ],
    );
  }
}
