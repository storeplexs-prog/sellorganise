import 'dart:async';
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
  await _fetch(url, file, onProgress);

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

/// Downloads [url] into [file]. Mobile networks often drop a long download,
/// so it carries on from the last byte instead of starting again.
Future<void> _fetch(
    String url, File file, void Function(double progress) onProgress) async {
  const tries = 12;
  var got = 0, total = 0;
  for (var n = 1;; n++) {
    final client = http.Client();
    IOSink? sink;
    try {
      final req = http.Request('GET', Uri.parse(url));
      if (got > 0) req.headers['Range'] = 'bytes=$got-';
      final res = await client.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200 && res.statusCode != 206) {
        throw Exception('Download failed (${res.statusCode})');
      }
      // A plain 200 means the server sent the whole file again.
      if (res.statusCode == 200) {
        got = 0;
        total = res.contentLength ?? 0;
      }
      sink = file.openWrite(mode: got == 0 ? FileMode.write : FileMode.append);
      await for (final chunk
          in res.stream.timeout(const Duration(seconds: 30))) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress(got / total);
      }
      if (total > 0 && got < total) throw Exception('Download stopped early');
      return;
    } catch (_) {
      if (n >= tries) rethrow;
    } finally {
      await sink?.close();
      client.close();
    }
    await Future<void>.delayed(const Duration(seconds: 2));
  }
}
