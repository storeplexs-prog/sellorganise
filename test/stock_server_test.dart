import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/logic.dart';
import 'package:sellorganise/ims/order_logic.dart';

/// The same cases functions/test/stock.test.js runs on the server's copy.
void main() {
  final shared = jsonDecode(
          File('test/fixtures/stock_cases.json').readAsStringSync())
      as Map<String, dynamic>;
  final all = {
    for (final e in (shared['skus'] as Map<String, dynamic>).entries)
      e.key: Msku.fromMap(e.key, e.value as Map<String, dynamic>)
  };
  final links = shared['links'] as Map<String, dynamic>;

  for (final c in shared['cases'] as List) {
    test('stock: ${c['name']}', () {
      final o = c['order'] as Map<String, dynamic>;
      final step = stockStep('${o['status']}', '${o['stockMove'] ?? ''}',
          damaged: o['damaged'] == true,
          upcoming: c['upcoming'] == true,
          packed: isPacked(o),
          putaway: '${o['putaway'] ?? ''}'.isNotEmpty);
      if (c['mark'] == null) {
        expect(step, null);
        return;
      }
      final m = all[links['${o['account']}|${o['sku']}'] ??
          findCode('${o['sku']}', all.keys)]!;
      expect(m.code, c['code']);
      if (c['mark'] == 'skip') {
        expect(m.counted, false);
        return;
      }
      expect(step == 'damage' ? 'damaged' : step, c['mark']);
      final qty = o['qty'] as num;
      final plan = planEntries([
        if (step == 'damage')
          Entry(AdjType.stockTransfer, m.code, qty)
        else
          Entry(step == 'out' ? AdjType.remove : AdjType.add, m.code, qty,
              good: !(step == 'in' && o['damaged'] == true)),
      ], all);
      expect(plan.errors, isEmpty);
      expect({
        for (final x in plan.changes)
          '${x.code}|${x.shelf}|${x.good ? 'good' : 'bad'}': x.delta
      }, c['changes']);
    });
  }
}
