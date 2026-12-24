import 'dart:typed_data';

/// Reader for old Excel files (.xls), which Flipkart still gives: every sheet,
/// plain cells.
List<List<List<String>>> readXls(Uint8List bytes) {
  try {
    return _sheets(_workbook(bytes));
  } on RangeError {
    throw const FormatException(
        'This Excel file is damaged. Open it in Excel and save it as .xlsx');
  }
}

/// The "Workbook" stream inside the file.
Uint8List _workbook(Uint8List b) {
  final d = ByteData.sublistView(b);
  int u32(int at) => d.getUint32(at, Endian.little);
  final size = 1 << d.getUint16(30, Endian.little);
  final miniSize = 1 << d.getUint16(32, Endian.little);
  int offset(int sector) => (sector + 1) * size;

  // Which sectors hold the table of sectors.
  final fatAt = <int>[];
  for (var i = 0; i < 109; i++) {
    final s = u32(76 + i * 4);
    if (s < 0xFFFFFFFA) fatAt.add(s);
  }
  var more = u32(68);
  for (var i = 0; i < u32(72) && more < 0xFFFFFFFA; i++) {
    for (var j = 0; j < size ~/ 4 - 1; j++) {
      final s = u32(offset(more) + j * 4);
      if (s < 0xFFFFFFFA) fatAt.add(s);
    }
    more = u32(offset(more) + size - 4);
  }
  final fat = <int>[
    for (final s in fatAt)
      for (var j = 0; j < size ~/ 4; j++) u32(offset(s) + j * 4)
  ];

  Uint8List chain(int start, List<int> table, Uint8List from, int step,
      int Function(int) at) {
    final out = BytesBuilder(copy: false);
    var s = start;
    for (var n = 0; s < 0xFFFFFFFA && n <= table.length; n++) {
      final a = at(s);
      if (a >= from.length) break;
      out.add(Uint8List.sublistView(
          from, a, a + step > from.length ? from.length : a + step));
      s = table[s];
    }
    return out.takeBytes();
  }

  final dir = chain(u32(48), fat, b, size, offset);
  final dd = ByteData.sublistView(dir);
  var rootStart = 0;
  int? start;
  var length = 0;
  for (var at = 0; at + 128 <= dir.length; at += 128) {
    final chars = dd.getUint16(at + 64, Endian.little) ~/ 2 - 1;
    if (chars <= 0 || chars > 31) continue;
    final name = String.fromCharCodes(
        [for (var i = 0; i < chars; i++) dd.getUint16(at + i * 2, Endian.little)]);
    if (dir[at + 66] == 5) rootStart = dd.getUint32(at + 116, Endian.little);
    if (name == 'Workbook' || name == 'Book') {
      start = dd.getUint32(at + 116, Endian.little);
      length = dd.getUint32(at + 120, Endian.little);
    }
  }
  if (start == null) {
    throw const FormatException(
        'This Excel file is password-protected or not a sheet. Open it in Excel and save it as .xlsx');
  }

  Uint8List all;
  if (length < u32(56)) {
    // Small streams live inside the root stream, in small sectors.
    final mini = chain(rootStart, fat, b, size, offset);
    final table = chain(u32(60), fat, b, size, offset);
    final td = ByteData.sublistView(table);
    all = chain(
        start,
        [
          for (var i = 0; i + 4 <= table.length; i += 4)
            td.getUint32(i, Endian.little)
        ],
        mini,
        miniSize,
        (s) => s * miniSize);
  } else {
    all = chain(start, fat, b, size, offset);
  }
  return all.length > length ? Uint8List.sublistView(all, 0, length) : all;
}

List<List<List<String>>> _sheets(Uint8List w) {
  final d = ByteData.sublistView(w);
  final records = <(int, int, int)>[]; // id, start, length
  for (var at = 0; at + 4 <= w.length;) {
    final id = d.getUint16(at, Endian.little);
    final len = d.getUint16(at + 2, Endian.little);
    if (at + 4 + len > w.length) break;
    records.add((id, at + 4, len));
    at += 4 + len;
  }

  final shared = <String>[];
  final starts = <int>[];
  for (var i = 0; i < records.length; i++) {
    final (id, at, len) = records[i];
    if (id == 0x002F) {
      throw const FormatException(
          'This Excel file is password-protected. Remove the password and upload again');
    }
    if (id == 0x0085 && w[at + 5] == 0) starts.add(d.getUint32(at, Endian.little));
    if (id == 0x00FC) {
      // Shared texts, which run on into CONTINUE records.
      final parts = [Uint8List.sublistView(w, at, at + len)];
      for (var j = i + 1; j < records.length && records[j].$1 == 0x003C; j++) {
        parts.add(Uint8List.sublistView(
            w, records[j].$2, records[j].$2 + records[j].$3));
      }
      final r = _Parts(parts);
      r.skip(4);
      final count = r.u32();
      for (var n = 0; n < count && !r.done; n++) {
        shared.add(r.text());
      }
    }
  }

  final out = <List<List<String>>>[];
  for (final from in starts) {
    final rows = <List<String>>[];
    void put(int row, int col, String v) {
      if (col > 200) return;
      while (rows.length <= row) {
        rows.add(<String>[]);
      }
      while (rows[row].length <= col) {
        rows[row].add('');
      }
      rows[row][col] = v;
    }

    var depth = 0;
    (int, int)? waiting; // a formula whose text is in the next record
    for (final (id, at, len) in records) {
      if (at - 4 < from) continue;
      if (id == 0x0809) depth++;
      if (id == 0x000A && --depth == 0) break;
      if (depth != 1) continue; // charts inside the sheet
      if (id == 0x0207 && waiting != null) {
        final r = _Parts([Uint8List.sublistView(w, at, at + len)]);
        put(waiting.$1, waiting.$2, r.text());
        waiting = null;
      }
      if (len < 6) continue;
      final row = d.getUint16(at, Endian.little);
      final col = d.getUint16(at + 2, Endian.little);
      switch (id) {
        case 0x00FD:
          final n = d.getUint32(at + 6, Endian.little);
          if (n < shared.length) put(row, col, shared[n]);
        case 0x0204:
          final r = _Parts([Uint8List.sublistView(w, at + 6, at + len)]);
          put(row, col, r.text());
        case 0x0203:
          put(row, col, _num(d.getFloat64(at + 6, Endian.little)));
        case 0x027E:
          put(row, col, _num(_rk(d.getUint32(at + 6, Endian.little))));
        case 0x00BD:
          for (var i = 0; 4 + i * 6 + 6 <= len - 2; i++) {
            put(row, col + i,
                _num(_rk(d.getUint32(at + 6 + i * 6, Endian.little))));
          }
        case 0x0006:
          if (d.getUint16(at + 12, Endian.little) != 0xFFFF) {
            put(row, col, _num(d.getFloat64(at + 6, Endian.little)));
          } else if (w[at + 6] == 0) {
            waiting = (row, col);
          }
      }
    }
    out.add(rows);
  }
  if (out.isEmpty) throw const FormatException('No sheet in this file');
  return out;
}

/// Excel's short way of storing a number.
double _rk(int v) {
  var x = (v & 2) != 0
      ? (v.toSigned(32) >> 2).toDouble()
      : (ByteData(8)..setUint32(4, v & 0xFFFFFFFC, Endian.little))
          .getFloat64(0, Endian.little);
  if ((v & 1) != 0) x /= 100;
  return x;
}

String _num(double x) =>
    x == x.truncateToDouble() && x.abs() < 1e15 ? '${x.toInt()}' : '$x';

/// Reads texts that may be split over several records.
class _Parts {
  _Parts(this.parts);
  final List<Uint8List> parts;
  var _part = 0, _at = 0;

  bool get done {
    while (_part < parts.length && _at >= parts[_part].length) {
      _part++;
      _at = 0;
    }
    return _part >= parts.length;
  }

  int u8() {
    if (done) return 0;
    return parts[_part][_at++];
  }

  int u16() => u8() | u8() << 8;
  int u32() => u16() | u16() << 16;

  void skip(int n) {
    while (n > 0 && !done) {
      final step = n < parts[_part].length - _at ? n : parts[_part].length - _at;
      _at += step;
      n -= step;
    }
  }

  String text() {
    var chars = u16();
    var flags = u8();
    final runs = (flags & 8) != 0 ? u16() : 0;
    final extra = (flags & 4) != 0 ? u32() : 0;
    final out = <int>[];
    while (chars > 0) {
      if (_at >= parts[_part].length) {
        if (done) break;
        flags = u8(); // a new part says again how wide the letters are
      }
      out.add((flags & 1) != 0 ? u16() : u8());
      chars--;
    }
    skip(runs * 4 + extra);
    return String.fromCharCodes(out);
  }
}
