import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/ledger.dart';
import 'package:sellorganise/ims/logic.dart';

void main() {
  test('an order removal reads like a ledger line', () {
    final r = movedRow('1', {
      'code': 'LOCK',
      'qty': -1,
      'stock': 370,
      'source': 'Order',
      'type': 'Remove',
      'note': 'Order 368592786643896640_1 (1 × 1LOCK-4MULTI)',
    }, null);
    expect(r.category, 'Order');
    expect(r.by, 'System');
    expect(r.orderId, '368592786643896640_1');
    expect(r.narration,
        'Removed against Order ID: 368592786643896640_1 (1 × 1LOCK-4MULTI)');
    expect(portalOfOrder(r.orderId), 'Meesho');
  });

  test('upcoming orders show as blocked, with the stock left free', () {
    final all = {
      'A': Msku.fromMap('A', {
        'code': 'A',
        'inv': {
          'Main': {'good': 10}
        }
      })
    };
    final rows = blockedRows([
      Hold('A', 2, 'x', 'OD1', DateTime(2026, 1, 1)),
      Hold('A', 3, 'x', 'OD2', DateTime(2026, 1, 2)),
    ], all, const {});
    expect([for (final r in rows) r.orderId], ['OD2', 'OD1']);
    expect([for (final r in rows) r.stock], [5, 8]);
    expect(rows.first.category, 'Blocked');
  });
}
