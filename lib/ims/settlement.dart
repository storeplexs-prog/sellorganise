/// Bank settlement per SKU, from Flipkart's listing file. The API does not
/// give it. Plain Dart, covered by tests.
library;

import 'logic.dart';

/// SKU (lower case) -> (settlement, the selling price it was worked out for).
/// Empty when the file has no settlement column.
Map<String, (num, num?)> readSettlement(List<List<List<String>>> sheets) {
  final out = <String, (num, num?)>{};
  for (final data in sheets) {
    final t = SheetTable.find(data, const ['sellerskuid']);
    if (t == null || !t.has(const ['banksettlement'])) continue;
    for (final (_, cells) in t.rows) {
      final sku = t.cell(cells, const ['sellerskuid']);
      final money = parseNum(t.cell(cells, const ['banksettlement']));
      if (sku.isEmpty || money == null) continue;
      out[sku.toLowerCase()] =
          (money, parseNum(t.cell(cells, const ['yoursellingprice'])));
    }
  }
  return out;
}
