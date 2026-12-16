import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

/// Downloads the new version and starts installing it over the current app.
/// Android: opens the system "Update this app?" screen.
/// Windows: runs the installer quietly, then the app reopens.
Future<void> downloadAndInstall(
    String url, void Function(double progress) onProgress) async {
  final dir = await getTemporaryDirectory();
  final name =
      Platform.isAndroid ? 'SellOrganise-update.apk' : 'SellOrganise-Setup.exe';
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  if (await file.exists()) await file.delete();

  final client = http.Client();
  try {
    final res = await client.send(http.Request('GET', Uri.parse(url)));
    if (res.statusCode != 200) {
      throw Exception('Download failed (${res.statusCode})');
    }
    final total = res.contentLength ?? 0;
    var got = 0;
    final sink = file.openWrite();
    await for (final chunk in res.stream) {
      sink.add(chunk);
      got += chunk.length;
      if (total > 0) onProgress(got / total);
    }
    await sink.close();
  } finally {
    client.close();
  }

  if (Platform.isAndroid) {
    final r = await OpenFilex.open(file.path,
        type: 'application/vnd.android.package-archive');
    if (r.type != ResultType.done) {
      throw Exception(r.message);
    }
  } else if (Platform.isWindows) {
    await Process.start(file.path, ['/SILENT', '/NORESTART'],
        mode: ProcessStartMode.detached);
    exit(0);
  }
}
