import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'ims/logic.dart';
import 'ims/xlsx.dart';

/// Writes our stock into the file a panel gave, ready to upload there.
class StockFile {
  StockFile(this.platform, this.bytes, this.filled, this.skipped);
  final String platform;
  final Uint8List bytes;

  /// Rows that got a new quantity.
  final int filled;

  /// SKUs left as they were: not linked, or no stock added yet.
  final List<String> skipped;
}

const _amazonSku = 'contributionsku1value';
const _amazonChannel = 'fulfillmentavailability1fulfillmentchannelcode';
const _amazonQty = 'fulfillmentavailability1quantity';

/// [qtyOf] gives the quantity to sell, or null to leave the row alone.
/// [amazonSkus] are added to Amazon's blank template.
StockFile fillStockFile(Uint8List bytes, int? Function(String sku) qtyOf,
    {List<String> amazonSkus = const []}) {
  final sheets = readSheets(bytes);
  for (var i = 0; i < sheets.length; i++) {
    final data = sheets[i];
    for (var h = 0; h < data.length && h < 10; h++) {
      final head = [for (final c in data[h]) normKey(c)];
      if (head.contains('listingid') && head.contains('stockquantity')) {
        return _flipkart(data, h, head, qtyOf);
      }
      if (head.contains('styleid') && head.contains('yourstockcount')) {
        return _meesho(bytes, i, data, h, head, qtyOf);
      }
      if (head.contains(_amazonSku) && head.contains(_amazonQty)) {
        return _amazon(bytes, i, data, h, head, qtyOf, amazonSkus);
      }
    }
  }
  throw const FormatException(
      'Not a Flipkart, Meesho or Amazon stock file');
}

String _at(List<String> row, int i) =>
    i >= 0 && i < row.length ? row[i].trim() : '';

StockFile _flipkart(List<List<String>> data, int h, List<String> head,
    int? Function(String) qtyOf) {
  final sku = head.indexOf('sku'), qty = head.indexOf('stockquantity');
  final out = [for (final r in data) [...r]];
  var filled = 0;
  final skipped = <String>[];
  for (var r = h + 1; r < out.length; r++) {
    final code = _at(out[r], sku);
    if (code.isEmpty) continue;
    final q = qtyOf(code);
    if (q == null) {
      skipped.add(code);
      continue;
    }
    while (out[r].length <= qty) {
      out[r].add('');
    }
    out[r][qty] = '$q';
    filled++;
  }
  final text = out
      .map((r) => r.map((c) => '"${c.replaceAll('"', '""')}"').join(','))
      .join('\n');
  return StockFile(
      'Flipkart', Uint8List.fromList(utf8.encode('$text\n')), filled, skipped);
}

StockFile _meesho(Uint8List bytes, int sheet, List<List<String>> data, int h,
    List<String> head, int? Function(String) qtyOf) {
  final serial = head.indexOf('serialno'),
      sku = head.indexOf('styleid'),
      qty = head.indexOf('yourstockcount');
  final cells = <(int, int), Object>{};
  final skipped = <String>[];
  for (var r = h + 1; r < data.length; r++) {
    // The row under the names explains the columns: it has no serial number.
    if (serial >= 0 && num.tryParse(_at(data[r], serial)) == null) continue;
    final code = _at(data[r], sku);
    if (code.isEmpty) continue;
    final q = qtyOf(code);
    if (q == null) {
      skipped.add(code);
    } else {
      cells[(r, qty)] = q;
    }
  }
  return StockFile(
      'Meesho', _patch(bytes, sheet, cells), cells.length, skipped);
}

StockFile _amazon(
    Uint8List bytes,
    int sheet,
    List<List<String>> data,
    int h,
    List<String> head,
    int? Function(String) qtyOf,
    List<String> amazonSkus) {
  final sku = head.indexOf(_amazonSku),
      channel = head.indexOf(_amazonChannel),
      qty = head.indexOf(_amazonQty);
  // Under the column names comes one example row, then the seller's rows.
  final first = h + 2;
  final rows = <String, int>{};
  var next = first;
  for (var r = first; r < data.length; r++) {
    final code = _at(data[r], sku);
    if (code.isEmpty) continue;
    rows[code] = r;
    next = r + 1;
  }
  final cells = <(int, int), Object>{};
  final skipped = <String>[];
  var filled = 0;
  for (final code in {...rows.keys, ...amazonSkus}) {
    final q = qtyOf(code);
    if (q == null) {
      skipped.add(code);
      continue;
    }
    var r = rows[code];
    if (r == null) {
      r = next++;
      cells[(r, sku)] = code;
      if (channel >= 0) cells[(r, channel)] = 'Fulfillment by Merchant (Default)';
    }
    cells[(r, qty)] = q;
    filled++;
  }
  return StockFile('Amazon', _patch(bytes, sheet, cells), filled, skipped);
}

String _column(int i) {
  var s = '';
  for (var n = i + 1; n > 0; n = (n - 1) ~/ 26) {
    s = String.fromCharCode(65 + (n - 1) % 26) + s;
  }
  return s;
}

int _columnOf(String ref) {
  var n = 0;
  for (final c in ref.codeUnits) {
    if (c < 65 || c > 90) break;
    n = n * 26 + (c - 64);
  }
  return n - 1;
}

XmlElement _element(String xml) =>
    XmlDocumentFragment.parse(xml).children.first.copy() as XmlElement;

/// Changes only the given cells (row and column from 0) of one sheet. All the
/// rest of the file, macros and drop-downs too, stays as the panel made it.
Uint8List _patch(Uint8List bytes, int sheet, Map<(int, int), Object> cells) {
  final zip = ZipDecoder().decodeBytes(bytes);
  // The same order as readSheets.
  final names = [
    for (final f in zip.files)
      if (f.name.startsWith('xl/worksheets/') && f.name.endsWith('.xml'))
        f.name
  ]..sort();
  final target = names[sheet];
  final doc = XmlDocument.parse(utf8.decode(
      zip.files.firstWhere((f) => f.name == target).content as List<int>));
  final sheetData = doc.descendants
      .whereType<XmlElement>()
      .firstWhere((e) => e.name.local == 'sheetData');

  final ordered = cells.keys.toList()
    ..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  for (final (r, c) in ordered) {
    final number = r + 1;
    XmlElement? row;
    var at = sheetData.children.length;
    for (var i = 0; i < sheetData.children.length; i++) {
      final e = sheetData.children[i];
      if (e is! XmlElement) continue;
      final n = int.tryParse(e.getAttribute('r') ?? '') ?? 0;
      if (n == number) row = e;
      if (n >= number) {
        at = i;
        break;
      }
    }
    if (row == null) {
      sheetData.children.insert(at, _element('<row r="$number"/>'));
      row = sheetData.children[at] as XmlElement;
    }

    final ref = '${_column(c)}$number';
    XmlElement? old;
    var place = row.children.length;
    for (var i = 0; i < row.children.length; i++) {
      final e = row.children[i];
      if (e is! XmlElement) continue;
      final col = _columnOf(e.getAttribute('r') ?? '');
      if (col == c) old = e;
      if (col >= c) {
        place = i;
        break;
      }
    }
    final style = old?.getAttribute('s');
    final s = style == null ? '' : ' s="$style"';
    final v = cells[(r, c)]!;
    final cell = _element(v is num
        ? '<c r="$ref"$s><v>$v</v></c>'
        : '<c r="$ref"$s t="inlineStr"><is><t>'
            '${const HtmlEscape(HtmlEscapeMode.element).convert('$v')}'
            '</t></is></c>');
    if (old != null) {
      row.children[place] = cell;
    } else {
      row.children.insert(place, cell);
    }
  }

  final out = Archive();
  for (final f in zip.files) {
    final content = f.name == target
        ? utf8.encode(doc.toXmlString())
        : f.content as List<int>;
    out.addFile(ArchiveFile(f.name, content.length, content));
  }
  return Uint8List.fromList(ZipEncoder().encode(out));
}

/// Stock priority: when a product has [below] pieces or fewer, only the
/// chosen [accounts] get them; the others are sent 0.
int priorityQty(int qty, String account, Map<String, dynamic>? p) {
  if (p == null || p['on'] != true) return qty;
  final accounts = (p['accounts'] as List?) ?? const [];
  final below = p['below'] is num ? (p['below'] as num).toInt() : 0;
  if (accounts.isEmpty || qty > below || accounts.contains(account)) return qty;
  return 0;
}
