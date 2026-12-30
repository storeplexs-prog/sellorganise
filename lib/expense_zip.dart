/// "Send to CA": one month's bills in a ZIP with the Excel sheet.
library;

import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'expense_logic.dart';
import 'ims/xlsx.dart';

String _clean(Object? v) => '${v ?? ''}'
    .trim()
    .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]+'), '-')
    .replaceAll(RegExp(r'\s+'), ' ');

/// Every bill file of [entries] with the name it gets in the ZIP:
/// Date_Supplier_InvoiceNo, numbered when two would be the same.
List<({String name, Map<String, dynamic> file})> caBills(
    Iterable<Map<String, dynamic>> entries) {
  final used = <String, int>{};
  final out = <({String name, Map<String, dynamic> file})>[];
  for (final e in entries) {
    if (e['cancelled'] == true) continue;
    for (final f in filesOf(e['bills'])) {
      final old = '${f['name']}';
      final dot = old.lastIndexOf('.');
      final ext = dot < 0 ? '' : old.substring(dot).toLowerCase();
      final supplier = _clean(e['supplier']);
      final invoice = _clean(e['invoiceNo']);
      var name = [
        _clean(e['date']),
        supplier.isEmpty ? _clean(e['type']) : supplier,
        invoice.isEmpty ? 'no-invoice' : invoice,
      ].join('_');
      final seen =
          used.update('$name$ext'.toLowerCase(), (x) => x + 1, ifAbsent: () => 1);
      if (seen > 1) name = '${name}_$seen';
      out.add((name: '$name$ext', file: f));
    }
  }
  return out;
}

Uint8List caZip(String month, Iterable<Map<String, dynamic>> entries,
    Map<String, Uint8List> bills) {
  final sheet = writeXlsx([
    expenseHeader,
    for (final e in entries)
      if (e['cancelled'] != true) expenseRow(e)
  ]);
  final zip = Archive()
    ..addFile(ArchiveFile('Kharcha_$month.xlsx', sheet.length, sheet));
  for (final b in bills.entries) {
    zip.addFile(ArchiveFile('bills/${b.key}', b.value.length, b.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(zip));
}
