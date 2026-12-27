import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/order_logic.dart';
import 'package:sellorganise/screens/putaway_page.dart';

void main() {
  test('returns add stock only through putaway', () {
    expect(stockStep('RTO', 'out'), null);
    expect(stockStep('Customer return', 'out'), null);
    expect(stockStep('RTO', 'out', putaway: true), 'in');
    expect(stockStep('Cancelled', 'out'), 'in');
    expect(stockStep('Cancelled', 'out', packed: true), null);
  });

  test('what can be scanned into a list', () {
    expect(putawayRefusal({'status': 'RTO'}, 'returns'), null);
    expect(putawayRefusal({'status': 'RTO'}, 'cancelled'), 'not a cancelled order');
    expect(putawayRefusal({'status': 'Cancelled'}, 'cancelled'), null);
    expect(putawayRefusal({'status': 'RTO', 'putaway': 'x'}, 'returns'),
        'already put away');
    expect(putawayRefusal({'status': 'RTO', 'putawayList': 'PUT-1'}, 'returns'),
        'already on PUT-1');
  });

  test('completing never adds a piece twice', () {
    expect(putawayAdds({'status': 'RTO', 'stockMove': 'out'}), true);
    expect(putawayAdds({'status': 'RTO', 'stockMove': 'in'}), false);
    expect(putawayAdds({'status': 'Cancelled', 'stockMove': 'skip'}), false);
    expect(putawayAdds({'status': 'Cancelled', 'stockMove': 'out'}), true);
  });
}
