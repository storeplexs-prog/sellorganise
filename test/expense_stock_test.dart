import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/expense_logic.dart';
import 'package:sellorganise/expense_stock.dart';

void main() {
  const codes = {'blue-light': 'BLUE-LIGHT', 'cycle-lock': 'cycle-lock'};
  Map<String, dynamic> buy(List<(String, num)> items,
          {String type = stockType, bool add = true}) =>
      {
        'type': type,
        'stockAdd': add,
        'items': [
          for (final (n, q) in items) {'name': n, 'qty': q, 'rate': 1}
        ],
      };

  test('stock is added once, then only the difference', () {
    final first = buy([('BLUE-LIGHT', 100), ('new thing', 5)]);
    final added = imsWanted(first, codes);
    expect(added, {'BLUE-LIGHT': 100});
    expect(notInInventory(first, codes), ['new thing']);
    final saved = readQty(qtyList(added));
    // Saved again unchanged: nothing moves.
    expect(qtyChange(saved, imsWanted(first, codes)), isEmpty);
    // Edited: 100 -> 80 takes 20 back, and the second product comes in.
    final edited = buy([('blue-light', 80), ('cycle-lock', 3)]);
    expect(qtyChange(saved, imsWanted(edited, codes)),
        {'BLUE-LIGHT': -20, 'cycle-lock': 3});
    // Cancelled: everything it added goes back.
    expect(qtyChange(saved, imsWanted({...first, 'cancelled': true}, codes)),
        {'BLUE-LIGHT': -100});
  });

  test('only what was asked for goes in', () {
    expect(imsWanted(buy([('BLUE-LIGHT', 1)], add: false), codes), isEmpty);
    expect(imsWanted(buy([('BLUE-LIGHT', 1)], type: otherType), codes),
        isEmpty);
    expect(
        packWanted(buy([('Box', 10), ('box', 5)], type: packagingType)),
        {'box': 15});
    expect(packWanted(buy([('Box', 10)])), isEmpty);
  });
}
