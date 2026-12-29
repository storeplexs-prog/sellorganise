/// Inventory rules for the IMS tab. Plain Dart only (no Firebase, no
/// Flutter), so every rule here is covered by tests in test/.
library;

const String mainShelf = 'Main';

/// Parts of the first Meesho combos, used until a combo is edited in the app.
const Map<String, Map<String, int>> defaultParts = {
  'MS-LOCK2': {'MS-LOCK1': 2},
  'MS-C1-M': {'MS-LOCK1': 1, 'MS-LIGHT-MC': 1},
  'MS-C2-M': {'MS-LOCK1': 2, 'MS-LIGHT-MC': 1},
  'MS-C3-M': {'MS-LOCK1': 1, 'MS-LIGHT-MC': 2},
  'MS-C4-M': {'MS-LOCK1': 2, 'MS-LIGHT-MC': 2},
  'MS-C1-B': {'MS-LOCK1': 1, 'MS-LIGHT-BL': 1},
  'MS-C2-B': {'MS-LOCK1': 2, 'MS-LIGHT-BL': 1},
};

String _str(dynamic v) => v == null ? '' : '$v'.trim();
num _num(dynamic v) =>
    v is num ? v : num.tryParse(_str(v).replaceAll(',', '')) ?? 0;

/// 5.0 -> "5", 5.5 -> "5.5".
String qtyText(num v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Extra product details: (key, label, other column names in Excel sheets).
const List<(String, String, List<String>)> detailFields = [
  ('length', 'Length (cm)', ['length']),
  ('breadth', 'Breadth (cm)', ['breadth', 'width']),
  ('height', 'Height (cm)', ['height']),
  ('weight', 'Weight (kg)', ['weight']),
  ('brand', 'Brand', []),
  ('color', 'Color', ['colour']),
  ('size', 'Size', []),
  ('hsn', 'HSN', ['hsncode']),
  ('mrp', 'MRP (₹)', ['mrp']),
  ('productId', 'Product ID', []),
  ('leadDays', 'Lead Time (days)', ['leadtimeindays', 'leadtime']),
  ('extra', 'Additional Info', []),
  ('parent', 'Parent SKU', ['parentproduct']),
];

const Set<String> numberDetails = {
  'length', 'breadth', 'height', 'weight', 'mrp', 'leadDays'
};

/// Days a new lot takes to arrive, when a product has no lead time of its own.
const int defaultLeadDays = 7;

/// What to do about one SKU, from what was sold in the last 30 days.
class Restock {
  const Restock(this.perDay, this.daysLeft, this.status, this.restock);
  final double perDay;

  /// Days until the stock is finished, or null when nothing sells.
  final int? daysLeft;

  /// 'Out of stock', 'Action needed', 'At risk' or 'OK'.
  final String status;

  /// Pieces to buy to cover the lead time and 30 days after it.
  final int restock;
}

Restock planFor(num stock, num sold30, num low, int leadDays) {
  final perDay = sold30 <= 0 ? 0.0 : sold30 / 30;
  final days = perDay == 0 ? null : (stock / perDay).floor();
  final want = (perDay * (30 + leadDays)).ceil();
  final restock = want > stock ? (want - stock).ceil() : 0;
  final status = stock <= 0
      ? 'Out of stock'
      : stock <= low || (days != null && days <= leadDays)
          ? 'Action needed'
          : days != null && days <= leadDays * 2
              ? 'At risk'
              : 'OK';
  return Restock(perDay, days, status, restock);
}

/// One master SKU: a single product, or a bundle made of other master SKUs.
class Msku {
  Msku({
    required this.code,
    this.name = '',
    this.contents = '',
    this.category = '',
    this.shelf = '',
    this.active = true,
    this.kit = false,
    this.cost,
    this.low = 5,
    this.parts = const {},
    this.inv = const {},
    this.photo = '',
    this.info = const {},
  });

  factory Msku.fromMap(String id, Map<String, dynamic> m) {
    final code = _str(m['code']).isEmpty ? id : _str(m['code']);
    final parts = <String, int>{};
    if (m['parts'] is Map) {
      (m['parts'] as Map).forEach((k, v) {
        final q = _num(v).toInt();
        if (q > 0) parts['$k'] = q;
      });
    } else {
      parts.addAll(defaultParts[code] ?? const {});
    }
    final inv = <String, Map<String, num>>{};
    if (m['inv'] is Map) {
      (m['inv'] as Map).forEach((k, v) {
        if (v is Map) {
          inv['$k'] = {'good': _num(v['good']), 'bad': _num(v['bad'])};
        }
      });
    }
    return Msku(
      code: code,
      name: _str(m['name']),
      contents: _str(m['contents']),
      category: _str(m['category']),
      shelf: _str(m['shelf']),
      active: m['active'] != false,
      kit: m['kit'] == true,
      cost: _str(m['cost']).isEmpty ? null : _num(m['cost']),
      low: _str(m['lowStock']).isEmpty ? 5 : _num(m['lowStock']),
      parts: parts,
      inv: inv,
      photo: _str(m['photo']),
      info: m['info'] is Map
          ? {
              for (final e in (m['info'] as Map).entries)
                if (_str(e.value).isNotEmpty) '${e.key}': _str(e.value)
            }
          : const {},
    );
  }

  final String code, name, contents, category, shelf;

  /// Small picture of the product, as base64 text ('' = none).
  final String photo;

  /// Size, weight, HSN and so on (see [detailFields]).
  final Map<String, String> info;
  int get leadDays => int.tryParse(info['leadDays'] ?? '') ?? defaultLeadDays;
  final bool active;

  /// Bundle that is also packed in advance (Kit Production) and has own stock.
  final bool kit;
  final num? cost;
  final num low;
  final Map<String, int> parts;

  /// shelf -> {good, bad}
  final Map<String, Map<String, num>> inv;

  bool get isBundle => parts.isNotEmpty;
  bool get counted => inv.isNotEmpty;

  /// The shelf used when none is given.
  String get homeShelf => shelf.isEmpty ? mainShelf : shelf;
  num at(String shelf, bool good) => inv[shelf]?[good ? 'good' : 'bad'] ?? 0;
  num get good => inv.values.fold(0, (a, c) => a + (c['good'] ?? 0));
  num get bad => inv.values.fold(0, (a, c) => a + (c['bad'] ?? 0));
}

/// Pieces kept aside for open kit jobs: code -> pieces.
Map<String, num> blockedFor(
    Iterable<(String code, num qty)> openJobs, Map<String, Msku> all) {
  final out = <String, num>{};
  for (final (code, qty) in openJobs) {
    all[code]?.parts.forEach((c, q) => out[c] = (out[c] ?? 0) + q * qty);
  }
  return out;
}

/// Adds the stock held by orders that have not taken it yet (upcoming ones).
/// A bundle holds its parts.
Map<String, num> withHolds(Map<String, num> blocked,
    Iterable<(String code, num qty)> holds, Map<String, Msku> all) {
  for (final (code, qty) in holds) {
    final m = all[code];
    if (m == null) continue;
    if (!m.isBundle) {
      blocked[code] = (blocked[code] ?? 0) + qty;
    } else {
      for (final p in m.parts.entries) {
        blocked[p.key] = (blocked[p.key] ?? 0) + p.value * qty;
      }
    }
  }
  return blocked;
}

num availableOf(Msku m, Map<String, num> blocked) =>
    m.good - (blocked[m.code] ?? 0);

/// How many of a bundle can still be packed from its parts.
/// Null when a part is missing or was never counted.
num? buildable(Msku b, Map<String, Msku> all, Map<String, num> blocked) {
  num? best;
  for (final e in b.parts.entries) {
    final c = all[e.key];
    if (c == null || !c.counted) return null;
    final free = availableOf(c, blocked);
    final can = free <= 0 ? 0 : (free / e.value).floor();
    if (best == null || can < best) best = can;
  }
  return best;
}

/// What can be sold now. Null = not counted yet.
num? sellable(Msku m, Map<String, Msku> all, Map<String, num> blocked) {
  if (!m.isBundle) return m.counted ? availableOf(m, blocked) : null;
  final fromParts = buildable(m, all, blocked);
  if (fromParts == null) return m.counted ? m.good : null;
  return m.good + fromParts;
}

/// A bundle's figures, worked out from its items: how many the shelf could
/// make in all, and how many of those are held by orders' blocked items.
(num total, num blocked)? bundleStock(
    Msku m, Map<String, Msku> all, Map<String, num> blocked) {
  final total = sellable(m, all, const {});
  final free = sellable(m, all, blocked);
  return total == null || free == null ? null : (total, total - free);
}

num? costOf(Msku m, Map<String, Msku> all) {
  if (m.cost != null || !m.isBundle) return m.cost;
  num t = 0;
  for (final e in m.parts.entries) {
    final c = all[e.key]?.cost;
    if (c == null) return null;
    t += c * e.value;
  }
  return t;
}

// ---------- Stock changes ----------

enum AdjType {
  add('Add'),
  remove('Remove'),
  replace('Replace'),
  stockTransfer('Stock Transfer'),
  shelfTransfer('Shelf Transfer');

  const AdjType(this.label);
  final String label;

  static AdjType? parse(String t) {
    final k = normKey(t);
    for (final a in values) {
      if (normKey(a.label) == k) return a;
    }
    return switch (k) {
      'inward' || 'in' || 'plus' => add,
      'outward' || 'out' || 'minus' || 'deduct' => remove,
      'set' || 'exact' => replace,
      _ => null,
    };
  }
}

class Entry {
  const Entry(this.type, this.code, this.qty,
      {this.shelf = '',
      this.toShelf = '',
      this.good = true,
      this.note = '',
      this.row});
  final AdjType type;
  final String code;
  final num qty;
  final String shelf;
  final String toShelf;
  final bool good;
  final String note;

  /// Excel row number, for error messages.
  final int? row;
}

/// One stock change on one shelf.
class Change {
  const Change(this.code, this.shelf, this.good, this.before, this.after,
      this.total, this.label, this.note,
      {this.exact = false});
  final String code, shelf, label, note;
  final bool good;
  final num before, after;

  /// Stock of this type on all shelves after the change.
  final num total;

  /// Replace: save the number itself, not the difference.
  final bool exact;
  num get delta => after - before;
}

class Plan {
  Plan(this.changes, this.errors);
  final List<Change> changes;
  final List<String> errors;
}

class _Sim {
  _Sim(this.all) {
    for (final m in all.values) {
      _inv[m.code] = {
        for (final e in m.inv.entries) e.key: {...e.value}
      };
    }
  }
  final Map<String, Msku> all;
  final _inv = <String, Map<String, Map<String, num>>>{};

  num at(String code, String shelf, bool good) =>
      _inv[code]?[shelf]?[good ? 'good' : 'bad'] ?? 0;
  bool has(String code, String shelf) => _inv[code]?[shelf] != null;
  num total(String code, bool good) => (_inv[code] ?? const {})
      .values
      .fold(0, (a, c) => a + (c[good ? 'good' : 'bad'] ?? 0));

  Change set(String code, String shelf, bool good, num after, String label,
      String note,
      {bool exact = false}) {
    final before = at(code, shelf, good);
    final cell = _inv
        .putIfAbsent(code, () => {})
        .putIfAbsent(shelf, () => {'good': 0, 'bad': 0});
    cell[good ? 'good' : 'bad'] = after;
    return Change(
        code, shelf, good, before, after, total(code, good), label, note,
        exact: exact);
  }

  /// Takes [qty] from the home shelf first, then from the other shelves.
  List<(String, num)>? takeFrom(String code, num qty, bool good) {
    final home = all[code]!.homeShelf;
    final shelves = <String>[
      home,
      ...((_inv[code] ?? const {}).keys.where((s) => s != home).toList()
        ..sort()),
    ];
    final out = <(String, num)>[];
    var left = qty;
    for (final s in shelves) {
      final have = at(code, s, good);
      if (have <= 0 || left <= 0) continue;
      final t = have < left ? have : left;
      out.add((s, t));
      left -= t;
    }
    return left > 0 ? null : out;
  }
}

/// Works out every change for [entries]. An entry with a problem is left out
/// completely and explained in [Plan.errors].
Plan planEntries(List<Entry> entries, Map<String, Msku> all) {
  final sim = _Sim(all);
  final changes = <Change>[];
  final errors = <String>[];

  for (final e in entries) {
    void err(String m) =>
        errors.add(e.row == null ? m : 'Row ${e.row}: $m');
    final m = all[e.code];
    if (m == null) {
      err('${e.code} is not in your master SKUs');
      continue;
    }
    if (e.qty < 0 || e.qty != e.qty.roundToDouble()) {
      err('${e.code}: quantity must be a whole number, 0 or more');
      continue;
    }
    if (e.qty == 0 && e.type != AdjType.replace) {
      err('${e.code}: quantity must be more than 0');
      continue;
    }
    for (final s in [e.shelf, e.toShelf]) {
      if (s.isNotEmpty && !validName(s)) {
        err('${e.code}: shelf name "$s" is not allowed');
      }
    }
    if ((e.shelf.isNotEmpty && !validName(e.shelf)) ||
        (e.toShelf.isNotEmpty && !validName(e.toShelf))) {
      continue;
    }

    // A bundle that is not packed in advance has no stock of its own:
    // adding or removing it moves the stock of its parts.
    if (m.isBundle && !m.kit) {
      if (e.type != AdjType.add && e.type != AdjType.remove) {
        err('${e.code} is a bundle. Change the stock of its parts instead');
        continue;
      }
      final missing = m.parts.keys.where((c) => !all.containsKey(c));
      if (missing.isNotEmpty) {
        err('${e.code}: part ${missing.join(', ')} is not in your master SKUs');
        continue;
      }
      final note = e.note.isEmpty
          ? '${qtyText(e.qty)} × ${e.code}'
          : '${e.note} (${qtyText(e.qty)} × ${e.code})';
      if (e.type == AdjType.add) {
        m.parts.forEach((c, q) {
          final sh = all[c]!.homeShelf;
          changes.add(sim.set(c, sh, e.good,
              sim.at(c, sh, e.good) + q * e.qty, e.type.label, note));
        });
      } else {
        final short = <String>[];
        final takes = <String, List<(String, num)>>{};
        m.parts.forEach((c, q) {
          final t = sim.takeFrom(c, q * e.qty, e.good);
          if (t == null) {
            short.add('$c (need ${qtyText(q * e.qty)}, '
                'have ${qtyText(sim.total(c, e.good))})');
          } else {
            takes[c] = t;
          }
        });
        if (short.isNotEmpty) {
          err('${e.code}: not enough stock of ${short.join(', ')}');
          continue;
        }
        takes.forEach((c, list) {
          for (final (s, q) in list) {
            changes.add(sim.set(
                c, s, e.good, sim.at(c, s, e.good) - q, e.type.label, note));
          }
        });
      }
      continue;
    }

    final shelf = e.shelf.isEmpty ? m.homeShelf : e.shelf;
    final have = sim.at(e.code, shelf, e.good);
    final kind = e.good ? 'good' : 'unsellable';
    String shortMsg() => '${e.code}: only ${qtyText(have)} $kind on shelf '
        '$shelf, cannot take ${qtyText(e.qty)}';

    switch (e.type) {
      case AdjType.add:
        changes.add(sim.set(
            e.code, shelf, e.good, have + e.qty, e.type.label, e.note));
      case AdjType.remove:
        if (e.shelf.isEmpty) {
          final t = sim.takeFrom(e.code, e.qty, e.good);
          if (t == null) {
            err('${e.code}: only ${qtyText(sim.total(e.code, e.good))} $kind '
                'in stock, cannot take ${qtyText(e.qty)}');
            continue;
          }
          for (final (s, q) in t) {
            changes.add(sim.set(e.code, s, e.good,
                sim.at(e.code, s, e.good) - q, e.type.label, e.note));
          }
        } else if (have < e.qty) {
          err(shortMsg());
        } else {
          changes.add(sim.set(
              e.code, shelf, e.good, have - e.qty, e.type.label, e.note));
        }
      case AdjType.replace:
        if (have == e.qty && sim.has(e.code, shelf)) continue;
        changes.add(sim.set(
            e.code, shelf, e.good, e.qty, e.type.label, e.note,
            exact: true));
      case AdjType.stockTransfer:
        if (have < e.qty) {
          err(shortMsg());
          continue;
        }
        changes.add(sim.set(
            e.code, shelf, e.good, have - e.qty, e.type.label, e.note));
        changes.add(sim.set(e.code, shelf, !e.good,
            sim.at(e.code, shelf, !e.good) + e.qty, e.type.label, e.note));
      case AdjType.shelfTransfer:
        if (e.toShelf.isEmpty || e.toShelf == shelf) {
          err('${e.code}: choose a different shelf to move to');
          continue;
        }
        if (have < e.qty) {
          err(shortMsg());
          continue;
        }
        changes.add(sim.set(
            e.code, shelf, e.good, have - e.qty, e.type.label, e.note));
        changes.add(sim.set(e.code, e.toShelf, e.good,
            sim.at(e.code, e.toShelf, e.good) + e.qty, e.type.label, e.note));
    }
  }
  return Plan(changes, errors);
}

/// Finishing a kit job: takes the parts out, puts packed kits in.
Plan planKit(Msku b, num qty, Map<String, Msku> all, String jobId) {
  const label = 'Kit Production';
  final sim = _Sim(all);
  final errors = <String>[];
  final changes = <Change>[];
  if (!b.isBundle) errors.add('${b.code} is not a bundle');
  if (qty <= 0 || qty != qty.roundToDouble()) {
    errors.add('Quantity must be a whole number above 0');
  }
  if (errors.isNotEmpty) return Plan(const [], errors);
  b.parts.forEach((c, q) {
    if (!all.containsKey(c)) {
      errors.add('$c is not in your master SKUs');
      return;
    }
    final t = sim.takeFrom(c, q * qty, true);
    if (t == null) {
      errors.add('$c: need ${qtyText(q * qty)}, '
          'have ${qtyText(sim.total(c, true))}');
      return;
    }
    for (final (s, x) in t) {
      changes.add(sim.set(
          c, s, true, sim.at(c, s, true) - x, label, 'Used in $jobId'));
    }
  });
  if (errors.isNotEmpty) return Plan(const [], errors);
  final sh = b.homeShelf;
  changes.add(sim.set(
      b.code, sh, true, sim.at(b.code, sh, true) + qty, label, 'Made in $jobId'));
  return Plan(changes, errors);
}

// ---------- Excel sheets ----------

String normKey(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

/// Names used as database keys: no slashes or other odd characters.
bool validName(String s) =>
    s.isNotEmpty && s.length <= 100 && !s.contains('/') && !s.startsWith('__') &&
    s != '.' && s != '..';

/// Sheet rows with a header row; columns are found by name, in any order.
class SheetTable {
  SheetTable._(this._cols, this.rows);
  final Map<String, int> _cols;

  /// (Excel row number, cells)
  final List<(int, List<String>)> rows;

  /// Finds the header row (first 10 rows). Null when [needed] is not there.
  static SheetTable? find(List<List<String>> data, List<String> needed) {
    for (var i = 0; i < data.length && i < 10; i++) {
      final cols = <String, int>{};
      for (var c = 0; c < data[i].length; c++) {
        final k = normKey(data[i][c]);
        if (k.isNotEmpty) cols.putIfAbsent(k, () => c);
      }
      if (needed.any(cols.containsKey)) {
        return SheetTable._(cols, [
          for (var r = i + 1; r < data.length; r++)
            if (data[r].any((v) => v.trim().isNotEmpty)) (r + 1, data[r]),
        ]);
      }
    }
    return null;
  }

  bool has(List<String> names) => names.any(_cols.containsKey);

  String cell(List<String> row, List<String> names) {
    for (final n in names) {
      final i = _cols[n];
      if (i != null) return i < row.length ? row[i].trim() : '';
    }
    return '';
  }
}

const mskuCols = ['mastersku', 'msku', 'sku', 'skucode', 'code'];
const _qtyCols = ['quantity', 'qty', 'newstock', 'stock'];
const _shelfCols = ['shelf', 'bin', 'shelfname', 'maptoshelf'];
const _accCols = ['account', 'channel', 'portal'];

num? parseNum(String t) => num.tryParse(t.replaceAll(RegExp(r'[,₹\s]'), ''));

/// Looks a code up without caring about capital letters.
String? findCode(String t, Iterable<String> codes) {
  final k = t.trim().toLowerCase();
  for (final c in codes) {
    if (c.toLowerCase() == k) return c;
  }
  return null;
}

/// Stock sheet -> entries. Rows with an empty quantity are skipped.
(List<Entry>, List<String>) readStockSheet(
    List<List<String>> data, Map<String, Msku> all, AdjType fallback,
    {Iterable<String> shelves = const []}) {
  final t = SheetTable.find(data, mskuCols);
  if (t == null) return (const [], ['No "Master SKU" column found']);
  if (!t.has(_qtyCols)) return (const [], ['No "Quantity" column found']);
  final out = <Entry>[];
  final errors = <String>[];
  final seenReplace = <String>{};
  for (final (row, r) in t.rows) {
    final raw = t.cell(r, mskuCols);
    final qt = t.cell(r, _qtyCols);
    if (raw.isEmpty && qt.isEmpty) continue;
    if (qt.isEmpty) continue;
    final code = findCode(raw, all.keys);
    if (code == null) {
      errors.add('Row $row: '
          '${raw.isEmpty ? 'master SKU is empty' : '$raw is not in your master SKUs'}');
      continue;
    }
    final q = parseNum(qt);
    if (q == null) {
      errors.add('Row $row: quantity "$qt" is not a number');
      continue;
    }
    final typeText = t.cell(r, ['adjustmenttype', 'type', 'action']);
    final type = typeText.isEmpty ? fallback : AdjType.parse(typeText);
    if (type == null) {
      errors.add('Row $row: adjustment type "$typeText" is not known');
      continue;
    }
    final kindText =
        normKey(t.cell(r, ['inventorytype', 'stocktype', 'sellable']));
    final good = switch (kindText) {
      '' || 'good' || 'sellable' || 'yes' => true,
      'unsellable' || 'bad' || 'damaged' || 'no' => false,
      _ => null,
    };
    if (good == null) {
      errors.add('Row $row: inventory type must be Good or Unsellable');
      continue;
    }
    String shelfName(String v) => findCode(v, shelves) ?? v;
    final shelf = shelfName(t.cell(r, _shelfCols));
    if (type == AdjType.replace) {
      final sh = shelf.isEmpty ? all[code]!.homeShelf : shelf;
      if (!seenReplace.add('$code|$sh|$good')) {
        errors.add('Row $row: $code is in the sheet twice');
        continue;
      }
    }
    out.add(Entry(type, code, q,
        shelf: shelf,
        toShelf: shelfName(t.cell(r, ['toshelf', 'shelftotransfer'])),
        good: good,
        note: t.cell(r, ['narration', 'comments', 'note', 'notes']),
        row: row));
  }
  if (out.isEmpty && errors.isEmpty) {
    errors.add('The Quantity column is empty. Fill it and upload again');
  }
  return (out, errors);
}

/// Master SKU sheet -> code: fields to save. Empty cells change nothing.
(Map<String, Map<String, dynamic>>, List<String>) readMskuSheet(
    List<List<String>> data, Map<String, Msku> all) {
  final t = SheetTable.find(data, mskuCols);
  if (t == null) return (const {}, ['No "Master SKU" column found']);
  final out = <String, Map<String, dynamic>>{};
  final errors = <String>[];
  for (final (row, r) in t.rows) {
    final raw = t.cell(r, mskuCols);
    if (!validName(raw)) {
      errors.add('Row $row: master SKU '
          '${raw.isEmpty ? 'is empty' : '"$raw" is not allowed'}');
      continue;
    }
    final code = findCode(raw, all.keys) ?? findCode(raw, out.keys) ?? raw;
    if (out.containsKey(code)) {
      errors.add('Row $row: $code is in the sheet twice');
      continue;
    }
    final d = <String, dynamic>{'code': code};
    void text(String key, List<String> names) {
      final v = t.cell(r, names);
      if (v.isNotEmpty) d[key] = v;
    }

    text('name', ['name', 'productname', 'masterskuname']);
    text('category', ['category', 'productcategory']);
    text('contents', ['contents', 'description']);
    text('shelf', _shelfCols);
    if (d['shelf'] != null && !validName('${d['shelf']}')) {
      errors.add('Row $row: shelf name "${d['shelf']}" is not allowed');
      continue;
    }
    var bad = false;
    void number(String key, List<String> names) {
      final v = t.cell(r, names);
      if (v.isEmpty) return;
      final x = parseNum(v);
      if (x == null || x < 0) {
        errors.add('Row $row: "$v" is not a correct number');
        bad = true;
      } else {
        d[key] = x;
      }
    }

    number('cost', ['cost', 'costprice', 'costperpiece']);
    number('lowStock', ['lowstock', 'lowstockalert', 'lowinventorythreshold']);
    final info = <String, dynamic>{};
    for (final (key, label, names) in detailFields) {
      final v = t.cell(r, [normKey(label), key.toLowerCase(), ...names]);
      if (v.isEmpty) continue;
      if (numberDetails.contains(key)) {
        final x = parseNum(v);
        if (x == null || x < 0) {
          errors.add('Row $row: "$v" is not a correct number');
          bad = true;
          continue;
        }
        info[key] = qtyText(x);
      } else {
        info[key] = v;
      }
    }
    if (info.isNotEmpty) d['info'] = info;
    final state = t.cell(r, ['status']).toLowerCase();
    if (state == 'active') d['active'] = true;
    if (state == 'inactive') d['active'] = false;
    if (bad) continue;
    if (!all.containsKey(code)) d['parts'] = <String, int>{};
    out[code] = d;
  }
  if (out.isEmpty && errors.isEmpty) errors.add('The sheet has no rows');
  return (out, errors);
}

/// Bundle sheet (one row per part) -> code: fields to save.
(Map<String, Map<String, dynamic>>, List<String>) readBundleSheet(
    List<List<String>> data, Map<String, Msku> all) {
  const bundleCols = ['bundlesku', 'bundle', 'combosku'];
  final t = SheetTable.find(data, bundleCols);
  if (t == null) return (const {}, ['No "Bundle SKU" column found']);
  final out = <String, Map<String, dynamic>>{};
  final bad = <String>{};
  final errors = <String>[];
  for (final (row, r) in t.rows) {
    final raw = t.cell(r, bundleCols);
    if (!validName(raw)) {
      errors.add('Row $row: bundle SKU is empty or not allowed');
      continue;
    }
    final code = findCode(raw, all.keys) ?? findCode(raw, out.keys) ?? raw;
    void err(String m) {
      errors.add('Row $row: $m');
      bad.add(code);
    }

    final part = findCode(t.cell(r, mskuCols), all.keys);
    final q = parseNum(t.cell(r, _qtyCols));
    if (part == null) {
      err('part "${t.cell(r, mskuCols)}" is not in your master SKUs');
      continue;
    }
    final why = partProblem(code, part, all);
    if (why != null) {
      err(why);
      continue;
    }
    if (q == null || q <= 0 || q != q.roundToDouble()) {
      err('quantity must be a whole number above 0');
      continue;
    }
    final d = out.putIfAbsent(
        code, () => {'code': code, 'parts': <String, int>{}});
    final name = t.cell(r, ['bundlename', 'name']);
    if (name.isNotEmpty) d['name'] = name;
    final kit = normKey(t.cell(r, ['packedkit', 'kit']));
    if (kit.isNotEmpty) d['kit'] = kit == 'yes' || kit == 'y' || kit == 'true';
    final parts = d['parts'] as Map<String, int>;
    parts[part] = (parts[part] ?? 0) + q.toInt();
  }
  // Never save half a bundle.
  out.removeWhere((k, _) => bad.contains(k));
  for (final code in out.keys.toList()) {
    final why = bundleProblem(code, all);
    if (why != null) {
      errors.add(why);
      out.remove(code);
    }
  }
  return (out, errors);
}

/// Why [part] cannot be inside bundle [code] (null = fine).
String? partProblem(String code, String part, Map<String, Msku> all) {
  if (part == code) return '$code cannot contain itself';
  if (all[part]?.isBundle ?? false) {
    return '$part is itself a bundle. Use single products as parts';
  }
  return null;
}

/// Why [code] cannot be turned into a bundle (null = fine).
String? bundleProblem(String code, Map<String, Msku> all) {
  final m = all[code];
  if (m == null || m.isBundle) return null;
  if (m.good + m.bad > 0) {
    return '$code already has its own stock, so it cannot become a bundle';
  }
  final used = all.values.where((x) => x.parts.containsKey(code));
  if (used.isNotEmpty) {
    return '$code is a part of ${used.first.code}, so it cannot become a bundle';
  }
  return null;
}

class LinkRow {
  const LinkRow(this.sku, this.account, this.master);
  final String sku, account, master;
}

(List<LinkRow>, List<String>) readLinkSheet(List<List<String>> data,
    Iterable<String> masters, List<String> accounts) {
  const skuCols = ['channelsku', 'listingsku', 'sellersku', 'skuid'];
  final t = SheetTable.find(data, skuCols);
  if (t == null) {
    return (
      const [],
      [
        'No "Channel SKU" column found. To add a marketplace listing file, '
            'use Link Channel SKUs → Upload listings'
      ]
    );
  }
  final out = <LinkRow>[];
  final errors = <String>[];
  final seen = <String>{};
  for (final (row, r) in t.rows) {
    final sku = t.cell(r, skuCols);
    final accText = t.cell(r, _accCols);
    final mText = t.cell(r, mskuCols);
    if (mText.isEmpty) continue; // not filled yet
    if (sku.isEmpty) {
      errors.add('Row $row: channel SKU is empty');
      continue;
    }
    final acc = findCode(accText, accounts);
    if (acc == null) {
      errors.add('Row $row: account "$accText" is not in your accounts');
      continue;
    }
    final m = findCode(mText, masters);
    if (m == null) {
      errors.add('Row $row: $mText is not in your master SKUs');
      continue;
    }
    if (!seen.add('$acc|$sku'.toLowerCase())) {
      errors.add('Row $row: $sku is in the sheet twice');
      continue;
    }
    out.add(LinkRow(sku, acc, m));
  }
  if (out.isEmpty && errors.isEmpty) {
    errors.add('The Master SKU column is empty. Fill it and upload again');
  }
  return (out, errors);
}

/// Flipkart reports wrap a SKU as """SKU:abc""".
String cleanSku(String v) {
  final t = v.replaceAll('"', '').trim();
  return t.startsWith('SKU:') ? t.substring(4).trim() : t;
}

/// A listing file from a seller panel -> channel SKU : product title.
/// Null when no sheet has a SKU column.
Map<String, String>? readListingFile(List<List<List<String>>> sheets) {
  const skuCols = [
    'sellerskuid', 'sellersku', 'merchantsku', 'channelsku', 'listingsku',
    'variantsku', 'styleid', 'skuid', 'sku' // styleid: Meesho
  ];
  const titleCols = [
    'producttitle', 'itemname', 'productname', 'listingtitle', 'title',
    'catalogname', 'name'
  ];
  Map<String, String>? best;
  for (final data in sheets) {
    final t = SheetTable.find(data, skuCols);
    if (t == null) continue;
    final out = <String, String>{};
    final seen = <String>{};
    final etsy = t.has(['variation1type']);
    var title = '', handle = '';
    for (final (_, r) in t.rows) {
      // Shopify writes the title only on the first row of a product.
      final h = t.cell(r, ['handle']);
      final own = t.cell(r, titleCols);
      if (own.isNotEmpty || h.isEmpty || h != handle) title = own;
      handle = h;
      final cell = t.cell(r, skuCols);
      // Etsy puts the SKUs of all variations in one cell.
      for (var sku in etsy ? cell.split(',') : [cell]) {
        sku = cleanSku(sku);
        // The help line under the headings is not a SKU.
        final low = sku.toLowerCase();
        if (sku.isEmpty ||
            sku.length > 100 ||
            sku.split(' ').length > 8 ||
            low.contains('identifier') ||
            low == 'product id/style id') {
          continue;
        }
        if (seen.add(low)) out[sku] = title;
      }
    }
    if (best == null || out.length > best.length) best = out;
  }
  return best;
}

(Map<String, String>, List<String>) readShelfSheet(
    List<List<String>> data, Iterable<String> masters,
    {Iterable<String> shelves = const []}) {
  final t = SheetTable.find(data, mskuCols);
  if (t == null) return (const {}, ['No "Master SKU" column found']);
  if (!t.has(_shelfCols)) return (const {}, ['No "Shelf" column found']);
  final out = <String, String>{};
  final errors = <String>[];
  for (final (row, r) in t.rows) {
    final sText = t.cell(r, _shelfCols);
    if (sText.isEmpty) continue;
    final code = findCode(t.cell(r, mskuCols), masters);
    if (code == null) {
      errors.add('Row $row: ${t.cell(r, mskuCols)} is not in your master SKUs');
    } else if (!validName(sText)) {
      errors.add('Row $row: shelf name "$sText" is not allowed');
    } else {
      out[code] =
          findCode(sText, shelves) ?? findCode(sText, out.values) ?? sText;
    }
  }
  if (out.isEmpty && errors.isEmpty) {
    errors.add('The Shelf column is empty. Fill it and upload again');
  }
  return (out, errors);
}
