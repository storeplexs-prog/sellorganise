import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/ship_filters.dart';

bool run(Map<String, Object?> on,
        {Map<String, String> order = const {},
        num qty = 1,
        String shipBy = ''}) =>
    passesShipFilters(on,
        value: (k) => order[k] ?? '',
        qty: qty,
        shipBy: shipBy,
        now: DateTime(2026, 1, 1, 10));

void main() {
  test('several values, quantity, payment and pincode', () {
    const order = {
      'Channel name': 'A',
      'Payment mode': 'PREPAID',
      'Buyer pincode': '110001'
    };
    expect(run({'Channel name': {'A', 'B'}}, order: order), true);
    expect(run({'Channel name': {'B'}}, order: order), false);
    expect(run({'Channel name': <String>{}}, order: order), true);
    expect(run({'Quantity': ('Greater than', 1)}, qty: 2), true);
    expect(run({'Quantity': ('Equal to', 1)}, qty: 2), false);
    expect(run({'Payment mode': 'COD'}, order: order), false);
    expect(run({'Buyer pincode': '1100'}, order: order), true);
  });

  test('dates and hours left', () {
    expect(run({'Fulfil by': const Days('2026-01-01', '2026-01-02')},
        shipBy: '2026-01-02 12:00'), true);
    expect(run({'SLA criteria': 2}, shipBy: '2026-01-01 11:30'), true);
    expect(run({'SLA criteria': 2}, shipBy: '2026-01-01 13:00'), false);
    expect(run({'SLA criteria': 16}, shipBy: '2026-01-01'), true);
    expect(run({'SLA criteria': 2}, shipBy: '2026-01-01 09:00'), false);
  });
}
