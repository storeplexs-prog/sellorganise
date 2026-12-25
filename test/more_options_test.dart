import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/logic.dart';
import 'package:sellorganise/screens/dispatch_page.dart';
import 'package:sellorganise/screens/process_screen.dart';
import 'package:sellorganise/screens/returns_page.dart';

void main() {
  test('product sheet reads size, weight, MRP and status', () {
    final (docs, errors) = readMskuSheet([
      ['Master SKU*', 'Name*', 'Length*', 'Weight*', 'MRP', 'Low Inventory Threshold', 'Status*'],
      ['A-1', 'Lock', '10', '0.2', '199', '4', 'Inactive'],
    ], const {});
    expect(errors, isEmpty);
    expect(docs['A-1']!['info'], {'length': '10', 'weight': '0.2', 'mrp': '199'});
    expect(docs['A-1']!['lowStock'], 4);
    expect(docs['A-1']!['active'], false);
  });

  test('planning says what to buy', () {
    final p = planFor(10, 60, 5, 7); // 2 a day
    expect(p.daysLeft, 5);
    expect(p.status, 'Action needed');
    expect(p.restock, 64);
    expect(planFor(0, 0, 5, 7).status, 'Out of stock');
    expect(planFor(50, 0, 5, 7).status, 'OK');
  });

  test('order filters, pasted IDs and overdue returns', () {
    final now = DateTime(2026, 12, 25);
    expect(dateMatches('Yesterday', '2026-12-24', now), true);
    expect(dateMatches('Today', '2026-12-24', now), false);
    expect(dateMatches('Last 7 days', '2026-12-19', now), true);
    expect(multiOrders([
      {'orderId': '1', 'sku': 'a', 'qty': 1},
      {'orderId': '1', 'sku': 'b', 'qty': 1},
      {'orderId': '2', 'sku': 'a', 'qty': 1},
    ]), {'1'});
    expect(splitIds('A1\nA2, A1 '), ['A1', 'A2']);
    expect(isOverdue({'status': 'RTO', 'date': '2026-11-01'}, now), true);
    expect(isOverdue({'status': 'RTO', 'date': '2026-12-20'}, now), false);
  });
}
