import 'dart:convert';

import 'package:barcode/barcode.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../labels/save.dart';
import '../widgets.dart';

/// A printable page with one Code 128 barcode per shelf.
String shelfLabelsHtml(Iterable<String> shelves,
    [String title = 'Shelf barcodes']) {
  const escape = HtmlEscape();
  final code = Barcode.code128();
  final cells = [
    for (final name in shelves)
      if (code.isValid(name))
        '<div>${code.toSvg(name, width: 260, height: 90, drawText: false)}'
            '<b>${escape.convert(name)}</b></div>'
  ].join();
  return '<!DOCTYPE html><meta charset="utf-8"><title>$title</title>'
      '<style>body{font-family:sans-serif;display:flex;flex-wrap:wrap;gap:12px}'
      'div{border:1px dashed #999;padding:12px;text-align:center;'
      'break-inside:avoid}b{display:block;margin-top:6px}</style>$cells';
}

/// Saves the page; open it and press print.
Future<void> giveShelfLabels(
    BuildContext context, Iterable<String> shelves,
    {String name = 'shelf-barcodes.html',
    String title = 'Shelf barcodes'}) async {
  try {
    final bytes = Uint8List.fromList(utf8.encode(shelfLabelsHtml(shelves, title)));
    if (kIsWeb) {
      await XFile.fromData(bytes, name: name, mimeType: 'text/html')
          .saveTo(name);
      if (context.mounted) toast(context, 'Downloaded $name. Open it and print.');
    } else {
      final path =
          await saveLabelFile(name, bytes, folder: 'SellOrganise Stock');
      if (context.mounted) toast(context, 'Saved: $path');
    }
  } catch (e) {
    if (context.mounted) toast(context, 'Could not save the file: $e');
  }
}
