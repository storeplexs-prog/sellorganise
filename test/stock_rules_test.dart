import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/order_logic.dart';
import 'package:sellorganise/processor.dart';

void main() {
  test('a new order takes stock at once, an upcoming one does not', () {
    expect(stockStep('Pending', ''), 'out');
    expect(stockStep('Pending', '', upcoming: true), null);
    expect(stockStep('Ready to ship', 'out'), null);
  });

  test('cancel: back by itself only if the parcel was not made up', () {
    expect(stockStep('Cancelled', 'out'), 'in');
    expect(stockStep('Cancelled', 'out', packed: true), null);
    expect(stockStep('Cancelled', 'out', packed: true, putaway: true), 'in');
    expect(stockStep('Cancelled', ''), null);
    expect(isPacked({'labelAt': 1}), true);
    expect(isPacked({'tDispatched': 1}), true);
    // Ready to ship with no label ever downloaded: stock comes back by itself.
    expect(isPacked({'status': 'Cancelled', 'packed': true, 'manifest': 'x'}), false);
    expect(isPacked({'status': 'Cancelled'}), false);
  });

  test('ship-by criteria', () {
    final now = DateTime(2026, 12, 27, 10);
    final o = {'shipByAt': '2026-12-27 13:00', 'date': '2026-12-26'};
    expect(withinSla(o, '2', now), false);
    expect(withinSla(o, '4', now), true);
    expect(withinSla(o, 'today', now), true);
    expect(withinSla({'date': '2026-12-28'}, 'today', now), false);
    expect(withinSla({'date': '2026-12-28'}, '', now), true);
  });
}
