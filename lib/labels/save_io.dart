import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

/// Saves a sorted label file and opens it (PDF viewer / zip app).
/// [open] false leaves opening to the caller. Android: phone's Download folder. Windows: user's Downloads folder.
Future<String?> saveLabelFile(String name, List<int> bytes,
        {String folder = 'SellOrganise Labels', bool open = true}) async {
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
  if (open) await OpenFilex.open(file.path);
  return file.path;
}
