import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/logic.dart';
import 'package:sellorganise/ims/order_logic.dart';
import 'package:sellorganise/processor.dart';
import 'package:sellorganise/screens/invi_extras.dart';
import 'package:sellorganise/screens/pick_settings.dart';
import 'package:sellorganise/stock_file.dart';

void main() {
  test('a schedule is due once, on its days, after its time', () {
    final fri = DateTime(2026, 12, 25, 10);
    expect(isDue('09:00', [5], '', fri), true);
    expect(isDue('11:00', [5], '', fri), false);
    expect(isDue('09:00', [1], '', fri), false);
    expect(isDue('09:00', [5], '2026-12-25', fri), false);
  });

  test('low stock goes only to priority accounts', () {
    final p = {'on': true, 'below': 2, 'accounts': ['A']};
    expect(priorityQty(2, 'B', p), 0);
    expect(priorityQty(2, 'A', p), 2);
    expect(priorityQty(3, 'B', p), 3);
    expect(priorityQty(2, 'B', null), 2);
  });

  test('order files give payment and courier', () {
    final (rows, _) = readOrderSheet([
      ['Order ID', 'SKU', 'Payment Mode', 'Ship Postal Code', 'Courier'],
      ['1', 'a', 'COD', '110001', 'Delhivery'],
    ]);
    expect(rows.single.more,
        {'payment': 'COD', 'pincode': '110001', 'courier': 'Delhivery'});
  });

  test('pick list has the chosen columns', () {
    final rows = pickRows(
        [
          {'orderId': '1', 'sku': 'b', 'qty': 1},
          {'orderId': '2', 'sku': 'a', 'qty': 3},
        ],
        (sku) => Msku(code: sku, shelf: 'S-$sku'),
        ['shelf'],
        'sku');
    expect(rows.first, ['SKU', 'Pieces', 'Orders', 'Shelf']);
    expect(rows[1][0], 'a');
    expect(rows[1][3], 'S-a');
  });

  test('today totals and late orders', () {
    final orders = [
      {'orderId': '1', 'sku': 'a', 'date': '2026-12-25', 'amount': 10},
      {'orderId': '2', 'sku': 'a', 'date': '2026-12-25', 'amount': 5,
       'status': 'Cancelled'},
    ];
    expect(dayTotals(orders, '2026-12-25'), (1, 10));
    final now = DateTime(2026, 12, 25);
    expect(slaState({'status': 'Pending', 'shipBy': '2026-12-24'}, now), 'late');
    expect(slaState({'status': 'Pending', 'shipBy': '2026-12-25'}, now), 'due');
    expect(slaState({'status': 'Shipped', 'shipBy': '2026-12-24'}, now), '');
  });
}
