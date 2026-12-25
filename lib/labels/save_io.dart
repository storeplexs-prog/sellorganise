import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

/// Saves a sorted label file and opens it (PDF viewer / zip app).
/// Android: phone's Download folder. Windows: user's Downloads folder.
Future<String?> saveLabelFile(String name, List<int> bytes,
        {String folder = 'SellOrganise Labels'}) async {
  final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  Directory? dir;
  if (Platform.isAndroid) {
    final pub = Directory('/storage/emulated/0/Download');
    if (await pub.exists()) dir = pub;
    dir ??= await getExternalStorageDirectory();
  } else {
    dir = await getDownloadsDirectory();
  }
  dir ??= await getApplicationDocumentsDirectory();
  final target = Directory('${dir.path}${Platform.pathSeparator}$folder');
  File file;
  try {
    await target.create(recursive: true);
    file = File('${target.path}${Platform.pathSeparator}$safe');
    await file.writeAsBytes(bytes, flush: true);
  } catch (_) {
    // Some phones block the public folder: use the app's own folder.
    final own = (Platform.isAndroid ? await getExternalStorageDirectory() : null) ??
        await getApplicationDocumentsDirectory();
    file = File('${own.path}${Platform.pathSeparator}$safe');
    await file.writeAsBytes(bytes, flush: true);
  }
  await OpenFilex.open(file.path);
  return file.path;
}

/// PDFs saved straight into the PC's Downloads folder after [since], newest
/// first. Our own sorted files live in a sub-folder, so they are not listed.
Future<List<String>> newLabelPdfs(DateTime since) async {
  if (!Platform.isWindows) return const [];
  try {
    final dir = await getDownloadsDirectory();
    if (dir == null) return const [];
    final found = <(String, DateTime)>[];
    await for (final f in dir.list(followLinks: false)) {
      if (f is! File || !f.path.toLowerCase().endsWith('.pdf')) continue;
      final at = (await f.stat()).modified;
      if (at.isAfter(since)) found.add((f.path, at));
    }
    found.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final f in found) f.$1];
  } catch (_) {
    return const [];
  }
}

Future<List<int>> readLabelPdf(String path) => File(path).readAsBytes();
