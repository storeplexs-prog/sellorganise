/// What a purchase adds to stock. The entry remembers what it has added, so
/// saving again, changing it or cancelling it moves only the difference.
library;

import 'expense_logic.dart';

num _n(Object? v) => v is num ? v : num.tryParse('${v ?? ''}'.trim()) ?? 0;
String _s(Object? v) => '${v ?? ''}'.trim();

/// The remembered list: code -> pieces.
Map<String, num> readQty(Object? list) => {
      for (final x in (list as List? ?? const []))
        _s((x as Map)['code']): _n(x['qty'])
    };

List<Map<String, dynamic>> qtyList(Map<String, num> m) => [
      for (final e in m.entries) {'code': e.key, 'qty': e.value}
    ];

Iterable<(String, num)> _items(Map<String, dynamic> e) sync* {
  for (final x in (e['items'] as List? ?? const [])) {
    final i = x as Map;
    final name = _s(i['name']);
    final qty = _n(i['qty']);
    if (name.isNotEmpty && qty > 0) yield (name, qty);
  }
}

/// Inventory pieces a stock purchase should have added. [codes] is the
/// Inventory's product codes by their small-letter form.
Map<String, num> imsWanted(
    Map<String, dynamic> e, Map<String, String> codes) {
  final out = <String, num>{};
  if (e['type'] != stockType ||
      e['stockAdd'] != true ||
      e['cancelled'] == true) {
    return out;
  }
  for (final (name, qty) in _items(e)) {
    final code = codes[name.toLowerCase()];
    if (code != null) out[code] = (out[code] ?? 0) + qty;
  }
  return out;
}

/// Items of a stock purchase that are not Inventory products.
List<String> notInInventory(
        Map<String, dynamic> e, Map<String, String> codes) =>
    [
      for (final (name, _) in _items(e))
        if (!codes.containsKey(name.toLowerCase())) name
    ];

/// Packaging material has its own stock, counted by name.
Map<String, num> packWanted(Map<String, dynamic> e) {
  final out = <String, num>{};
  if (e['type'] != packagingType || e['cancelled'] == true) return out;
  for (final (name, qty) in _items(e)) {
    final key = name.toLowerCase();
    out[key] = (out[key] ?? 0) + qty;
  }
  return out;
}

/// How much to move to go from [had] to [want]; nothing that stays the same.
Map<String, num> qtyChange(Map<String, num> had, Map<String, num> want) => {
      for (final k in {...had.keys, ...want.keys})
        if ((want[k] ?? 0) != (had[k] ?? 0)) k: (want[k] ?? 0) - (had[k] ?? 0)
    };
