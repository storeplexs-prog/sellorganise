import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/screens/ops_board.dart';
import 'package:sellorganise/screens/returns_page.dart';
import 'package:sellorganise/screens/so_table.dart';

void main() {
  final now = DateTime(2026, 12, 27, 12);

  test('an order not yet open for packing is upcoming, not new', () {
    final o = {'status': 'Pending', 'dispatchAfter': '2026-12-28 09:00'};
    expect(isUpcoming(o, now), true);
    expect(isUpcoming({...o, 'dispatchAfter': '2026-12-27 09:00'}, now), false);
    expect(isUpcoming({'status': 'Pending', 'hold': 'Yes'}, now), true);
    // A later ship-by date alone does not make an order upcoming.
    expect(isUpcoming({'status': 'Pending', 'shipBy': '2026-12-30'}, now), false);
  });

  test('a return on the way is open until it is scanned', () {
    final o = {'status': 'Shipped', 'retType': 'Courier Return'};
    expect(inReturnTab(o, 'Open', now), true);
    expect(inReturnTab(o, 'Unscanned', now), false);
    final after = {...o, ...scanned(o)};
    expect(after['status'], 'RTO');
    expect(inReturnTab(after, 'Scanned', now), true);
    expect(inReturnTab(after, 'Open', now), false);
  });

  test('a return that reached you leaves Open', () {
    for (final o in [
      {'status': 'RTO', 'retType': 'Courier Return'},
      {'status': 'Cancelled', 'retType': 'Courier Return', 'retState': 'completed'},
    ]) {
      expect(inReturnTab(o, 'Open', now), false);
      expect(inReturnTab(o, 'Unscanned', now), true);
    }
  });

  test('csv keeps commas and quotes', () {
    expect(csvText([['a,b', 'c"d']]), '"a,b","c""d"');
  });

  test('a wrong received can be taken back until it is on a shelf', () {
    final o = {
      'status': 'RTO',
      'retType': 'Courier Return',
      'retState': 'created',
      'received': '2026-12-27',
    };
    expect(canUnscan(o), isTrue);
    final back = {...o, ...unscanned(o)};
    expect(back['status'], 'Shipped');
    expect(back['received'], '');
    expect(canUnscan({...o, 'putaway': '2026-12-28'}), isFalse);
    expect(unscanned({...o, 'retState': 'completed'}).containsKey('status'),
        isFalse);
  });
}
