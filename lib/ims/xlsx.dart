import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'xls.dart';

/// Small Excel reader / writer: first sheet, plain cells.

Iterable<XmlElement> _all(XmlNode n, String name) =>
    n.descendants.whereType<XmlElement>().where((e) => e.name.local == name);

/// Reads the first sheet of an .xlsx or .xls file, or a .csv file.
List<List<String>> readSheet(Uint8List bytes) {
  if (bytes.length > 1 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
    return _readXlsx(bytes);
  }
  if (bytes.length > 1 && bytes[0] == 0xD0 && bytes[1] == 0xCF) {
    return readXls(bytes).first;
  }
  return readCsv(utf8.decode(bytes, allowMalformed: true));
}

/// Every sheet of the file. Marketplace files often start with a help sheet.
List<List<List<String>>> readSheets(Uint8List bytes) {
  if (bytes.length > 1 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
    final names = ZipDecoder()
        .decodeBytes(bytes)
        .files
        .map((f) => f.name)
        .where((n) => n.startsWith('xl/worksheets/') && n.endsWith('.xml'))
        .toList()
      ..sort();
    return [for (final n in names) _readXlsx(bytes, n)];
  }
  if (bytes.length > 1 && bytes[0] == 0xD0 && bytes[1] == 0xCF) {
    return readXls(bytes);
  }
  return [readSheet(bytes)];
}

List<List<String>> _readXlsx(Uint8List bytes, [String? sheet]) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final files = {for (final f in zip.files) f.name: f};
  XmlDocument? doc(String name) {
    final f = files[name];
    return f == null
        ? null
        : XmlDocument.parse(utf8.decode(f.content as List<int>));
  }

  final shared = <String>[];
  final ss = doc('xl/sharedStrings.xml');
  if (ss != null) {
    for (final si in _all(ss, 'si')) {
      shared.add(_text(si));
    }
  }

  // First sheet, in the order shown in Excel.
  String? path = sheet;
  final wb = doc('xl/workbook.xml');
  final rels = doc('xl/_rels/workbook.xml.rels');
  if (path == null && wb != null && rels != null) {
    final sheets = _all(wb, 'sheet');
    if (sheets.isNotEmpty) {
      String? rid;
      for (final a in sheets.first.attributes) {
        if (a.name.local == 'id' && a.name.prefix != null) rid = a.value;
      }
      for (final r in _all(rels, 'Relationship')) {
        if (r.getAttribute('Id') == rid) {
          final t = r.getAttribute('Target') ?? '';
          path = t.startsWith('/') ? t.substring(1) : 'xl/$t';
        }
      }
    }
  }
  if (path == null || !files.containsKey(path)) {
    final names = files.keys
        .where((n) => n.startsWith('xl/worksheets/') && n.endsWith('.xml'))
        .toList()
      ..sort();
    if (names.isEmpty) throw const FormatException('No sheet in this file');
    path = names.first;
  }

  final out = <List<String>>[];
  for (final row in _all(doc(path)!, 'row')) {
    final at = int.tryParse(row.getAttribute('r') ?? '') ?? out.length + 1;
    if (at > 100000) break;
    while (out.length < at) {
      out.add(<String>[]);
    }
    final cells = out[at - 1];
    for (final c in row.childElements.where((e) => e.name.local == 'c')) {
      final ref = c.getAttribute('r');
      final col = ref == null ? cells.length : _colIndex(ref);
      if (col > 200) continue;
      while (cells.length <= col) {
        cells.add('');
      }
      final type = c.getAttribute('t');
      final vs = c.childElements.where((e) => e.name.local == 'v');
      final v = vs.isEmpty ? '' : vs.first.innerText;
      cells[col] = switch (type) {
        's' => shared.elementAtOrNull(int.tryParse(v) ?? -1) ?? '',
        'inlineStr' => _text(c),
        'e' => '',
        _ => v,
      };
    }
  }
  return out;
}

/// Text of a cell, without the small reading guides (rPh) some files have.
String _text(XmlElement e) => _all(e, 't')
    .where((t) => t.parentElement?.name.local != 'rPh')
    .map((t) => t.innerText)
    .join();

int _colIndex(String ref) {
  var n = 0;
  for (final c in ref.toUpperCase().codeUnits) {
    if (c < 65 || c > 90) break;
    n = n * 26 + (c - 64);
  }
  return n - 1;
}

String _colName(int i) {
  var s = '';
  for (var n = i + 1; n > 0; n = (n - 1) ~/ 26) {
    s = String.fromCharCode(65 + (n - 1) % 26) + s;
  }
  return s;
}

List<List<String>> readCsv(String text) {
  var t = text;
  if (t.startsWith('\uFEFF')) t = t.substring(1);
  final first = t.split('\n').first;
  final sep = [',', '\t', ';'].reduce(
      (a, b) => b.allMatches(first).length > a.allMatches(first).length ? b : a);
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endRow() {
    row.add(cell.toString());
    cell.clear();
    rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < t.length; i++) {
    final c = t[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < t.length && t[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(c);
      }
    } else if (c == '"' && cell.isEmpty) {
      // Only at the start of a cell: an inch mark (12") is just a letter.
      quoted = true;
    } else if (c == sep) {
      row.add(cell.toString());
      cell.clear();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

/// Makes an .xlsx file. The first row is the bold header.
Uint8List writeXlsx(List<List<Object?>> rows, {String sheet = 'Sheet1'}) {
  String esc(String s) => s
      .replaceAll(RegExp('[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
  const head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

  final b = StringBuffer('$head<worksheet xmlns="$main"><sheetViews>'
      '<sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" '
      'activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>');
  final width = rows.isEmpty ? 0 : rows.first.length;
  if (width > 0) {
    b.write('<cols>');
    for (var c = 0; c < width; c++) {
      var w = 10;
      for (final r in rows.take(300)) {
        final l = c < r.length ? '${r[c] ?? ''}'.length + 3 : 0;
        if (l > w) w = l;
      }
      b.write('<col min="${c + 1}" max="${c + 1}" '
          'width="${w > 50 ? 50 : w}" customWidth="1"/>');
    }
    b.write('</cols>');
  }
  b.write('<sheetData>');
  for (var r = 0; r < rows.length; r++) {
    b.write('<row r="${r + 1}">');
    for (var c = 0; c < rows[r].length; c++) {
      final v = rows[r][c];
      if (v == null || v == '') continue;
      final ref = '${_colName(c)}${r + 1}';
      final st = r == 0 ? ' s="1"' : '';
      b.write(v is num
          ? '<c r="$ref"$st><v>$v</v></c>'
          : '<c r="$ref"$st t="inlineStr"><is><t xml:space="preserve">'
              '${esc('$v')}</t></is></c>');
    }
    b.write('</row>');
  }
  b.write('</sheetData></worksheet>');

  final zip = Archive();
  void add(String name, String text) {
    final d = Uint8List.fromList(utf8.encode(text));
    zip.addFile(ArchiveFile(name, d.length, d));
  }

  const ct = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  add(
      '[Content_Types].xml',
      '$head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="$ct.sheet.main+xml"/>'
          '<Override PartName="/xl/styles.xml" ContentType="$ct.styles+xml"/>'
          '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="$ct.worksheet+xml"/></Types>');
  add(
      '_rels/.rels',
      '$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>');
  add(
      'xl/workbook.xml',
      '$head<workbook xmlns="$main" xmlns:r="$rel"><sheets>'
          '<sheet name="${esc(sheet)}" sheetId="1" r:id="rId1"/></sheets></workbook>');
  add(
      'xl/_rels/workbook.xml.rels',
      '$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/>'
          '<Relationship Id="rId2" Type="$rel/styles" Target="styles.xml"/></Relationships>');
  add(
      'xl/styles.xml',
      '$head<styleSheet xmlns="$main"><fonts count="2">'
          '<font><sz val="11"/><name val="Calibri"/></font>'
          '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
          '<fills count="2"><fill><patternFill patternType="none"/></fill>'
          '<fill><patternFill patternType="gray125"/></fill></fills>'
          '<borders count="1"><border/></borders>'
          '<cellStyleXfs count="1"><xf/></cellStyleXfs>'
          '<cellXfs count="2"><xf xfId="0"/><xf xfId="0" fontId="1" applyFont="1"/></cellXfs></styleSheet>');
  add('xl/worksheets/sheet1.xml', b.toString());
  return Uint8List.fromList(ZipEncoder().encode(zip));
}
