import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'ui.dart';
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

/// Newest build already offered, the one the phone was reminded about, and
/// whether the popup is open now.
int _offered = 0, _reminded = 0;
bool _open = false;

bool get _isPhone => defaultTargetPlatform == TargetPlatform.android;

/// The PC app looks now, every 3 minutes and when it comes to the front.
///
/// The phone updates as the app is opened: the download starts by itself and
/// Android asks to install. Only if that does not go through, a popup shows
/// when the person comes back to the app. Call the returned function to stop.
VoidCallback watchForUpdates(BuildContext context) {
  // The web page is new on every reload, so it never asks.
  if (kIsWeb || appBuild == 0) return () {};
  void check({bool opening = false}) {
    if (context.mounted) checkForUpdate(context, opening: opening);
  }

  final timer = _isPhone
      ? null
      : Timer.periodic(const Duration(minutes: 3), (_) => check());
  final life = AppLifecycleListener(onResume: check);
  check(opening: true);
  return () {
    timer?.cancel();
    life.dispose();
  };
}

/// Installs a newer build if there is one for this device.
Future<void> checkForUpdate(BuildContext context,
    {bool opening = false}) async {
  if (kIsWeb || appBuild == 0 || _open) return;
  num latest;
  try {
    final r = await http
        .get(Uri.parse('$_versionUrl?t=${DateTime.now().millisecondsSinceEpoch}'))
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return;
    final v = jsonDecode(r.body) as Map;
    // A release that only changed the PC or web does not reach the phone.
    final b = _isPhone ? v['phone'] ?? v['build'] : v['build'];
    if (b is! num) return;
    latest = b;
  } catch (_) {
    return; // No internet: try next time.
  }
  if (latest <= appBuild || _open || !context.mounted) return;
  var auto = false;
  if (_isPhone && opening) {
    if (latest <= _offered) return;
    auto = true;
  } else if (_isPhone) {
    // Back in the app and still old: the install did not go through.
    if (latest != _offered || latest <= _reminded) return;
    _reminded = latest.toInt();
  } else if (latest <= _offered) {
    return;
  }
  _offered = latest.toInt();
  _open = true;

  final url = _installerUrl(latest.toInt());
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) =>
        _UpdateDialog(url: url, latest: latest.toInt(), auto: auto),
  );
  _open = false;
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog(
      {required this.url, required this.latest, required this.auto});
  final String url;
  final int latest;

  /// Start the download without waiting for a tap.
  final bool auto;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  double? _progress;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.auto) _update();
  }

  Future<void> _update() async {
    setState(() {
      _progress = 0;
      _error = null;
    });
    try {
      await downloadAndInstall(widget.url, (p) {
        if (mounted) setState(() => _progress = p);
      });
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _progress = null;
          _error =
              'The download did not finish. Check your internet and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _progress != null;
    final phone = MediaQuery.sizeOf(context).width < 600;
    return Dialog(
      // A card at the bottom on the phone, in the middle on the PC.
      alignment: phone ? Alignment.bottomCenter : Alignment.center,
      insetPadding: const EdgeInsets.all(14),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                  decoration: const BoxDecoration(gradient: AppColors.night),
                  child: Column(children: [
                    const LogoMark(size: 64),
                    const SizedBox(height: 14),
                    const Text('A new update is here',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text('Version ${widget.latest}',
                        style: const TextStyle(color: Color(0xFFC9CAE8))),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 14),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (busy) ...[
                          LinearProgressIndicator(
                              value: _progress == 0 ? null : _progress,
                              minHeight: 8,
                              borderRadius: BorderRadius.circular(8)),
                          const SizedBox(height: 8),
                          Text(
                              'Downloading… ${((_progress ?? 0) * 100).toStringAsFixed(0)}%',
                              textAlign: TextAlign.center),
                          const SizedBox(height: 8),
                        ] else ...[
                          const Text(
                              'It takes a minute. Your data stays as it is.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppColors.muted)),
                          if (_error != null) ...[
                            const SizedBox(height: 10),
                            Text(_error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: AppColors.red)),
                          ],
                          const SizedBox(height: 16),
                          SizedBox(
                            height: 52,
                            child: FilledButton(
                                onPressed: _update,
                                child: const Text('Update now',
                                    style: TextStyle(fontSize: 16))),
                          ),
                          if (_error != null)
                            OutlinedButton(
                                onPressed: () => launchUrl(
                                    Uri.parse(widget.url),
                                    mode: LaunchMode.externalApplication),
                                child: const Text('Download in browser')),
                          TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Later')),
                        ],
                      ]),
                ),
              ]),
        ),
      ),
    );
  }
}
