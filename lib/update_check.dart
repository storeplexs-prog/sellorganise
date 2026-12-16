import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Build number baked in at build time (--dart-define=BUILD=...).
const int appBuild = int.fromEnvironment('BUILD', defaultValue: 0);

const _versionUrl = 'https://storeplexs-prog.github.io/sellorganise/version.json';
const _apkUrl =
    'https://github.com/storeplexs-prog/sellorganise/releases/latest/download/SellOrganise.apk';
const _setupUrl =
    'https://github.com/storeplexs-prog/sellorganise/releases/latest/download/SellOrganise-Setup.exe';

/// Phone/PC apps: checks for a newer build and offers to download it.
/// The web app always loads the newest version, so it skips this.
Future<void> checkForUpdate(BuildContext context) async {
  if (kIsWeb || appBuild == 0) return;
  try {
    final r = await http
        .get(Uri.parse('$_versionUrl?t=${DateTime.now().millisecondsSinceEpoch}'))
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return;
    final latest = (jsonDecode(r.body) as Map)['build'];
    if (latest is! num || latest <= appBuild) return;
    if (!context.mounted) return;
    final url = defaultTargetPlatform == TargetPlatform.android ? _apkUrl : _setupUrl;
    ScaffoldMessenger.of(context).showMaterialBanner(MaterialBanner(
      leading: const Icon(Icons.system_update_alt),
      content: const Text('A new version of SellOrganise is ready.'),
      actions: [
        TextButton(
          onPressed: () =>
              ScaffoldMessenger.of(context).hideCurrentMaterialBanner(),
          child: const Text('Later'),
        ),
        FilledButton(
          onPressed: () {
            ScaffoldMessenger.of(context).hideCurrentMaterialBanner();
            launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
          },
          child: const Text('Update now'),
        ),
      ],
    ));
  } catch (_) {
    // No internet or no version file: try next time.
  }
}
