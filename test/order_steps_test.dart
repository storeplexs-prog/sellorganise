import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/bulk.dart';
import 'package:sellorganise/screens/order_detail_page.dart';

void main() {
  test('each step is timed when it is made', () {
    final at = DateTime(2026, 12, 27, 10);
    final m = stamped({'status': 'Shipped'}, at);
    expect(m['tDispatched'], at.millisecondsSinceEpoch);
    expect(stamped({'picked': true}, at).containsKey('tPicked'), true);
  });

  test('a packed order has passed picking but is not dispatched', () {
    final done = {
      for (final (name, yes, _) in orderSteps({'status': 'Ready to ship'}, null))
        name: yes
    };
    expect(done['Picked'], true);
    expect(done['Packed'], true);
    expect(done['Dispatched'], false);
  });

  test('history times sort oldest first, across days', () {
    final shown = [
      '28 Dec 2026, 2:21 PM',
      '27 Dec 2026, 10:07 PM',
      '27 Dec 2026, 4:50 PM',
    ]..sort((a, b) => stepOrder(a).compareTo(stepOrder(b)));
    expect(shown.first, '27 Dec 2026, 4:50 PM');
    expect(shown.last, '28 Dec 2026, 2:21 PM');
  });
}
