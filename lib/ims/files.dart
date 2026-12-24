import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../labels/save.dart';
import '../widgets.dart';
import 'xlsx.dart';

/// Lets the user choose an Excel / CSV file. Null = cancelled.
/// [text] also allows .txt (Amazon listing reports).
Future<(String, Uint8List)?> pickSheet({bool text = false}) async {
  final f = await openFile(acceptedTypeGroups: [
    XTypeGroup(label: 'Excel or CSV', extensions: [
      'xlsx',
      'xls',
      'csv',
      if (text) 'txt'
    ], mimeTypes: [
      if (text) 'text/plain',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'text/csv',
      'text/comma-separated-values',
      'application/csv',
      'application/vnd.ms-excel',
    ]),
  ]);
  if (f == null) return null;
  return (f.name, await f.readAsBytes());
}

/// Makes an Excel file and gives it to the user: browser download on the
/// website, Downloads / SellOrganise Stock on PC and phone.
Future<void> giveSheet(
    BuildContext context, String name, List<List<Object?>> rows) async {
  try {
    final bytes = writeXlsx(rows);
    if (kIsWeb) {
      await XFile.fromData(bytes,
              name: name,
              mimeType:
                  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
          .saveTo(name);
      if (context.mounted) toast(context, 'Downloaded $name');
    } else {
      final path = await saveLabelFile(name, bytes, folder: 'SellOrganise Stock');
      if (context.mounted) toast(context, 'Saved: $path');
    }
  } catch (e) {
    if (context.mounted) toast(context, 'Could not save the file: $e');
  }
}
