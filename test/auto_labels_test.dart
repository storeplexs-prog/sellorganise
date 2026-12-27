import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/screens/mobile/auto_labels.dart';

void main() {
  test('auto labels are kept apart by account and by printed or not', () {
    final rows = [
      {'account': 'Flipkart B', 'auto': true},
      {'account': 'Flipkart A', 'auto': true, 'labelAt': 1},
      {'account': 'Flipkart B', 'auto': true},
    ];
    expect(byAccount(rows).keys.toList(), ['Flipkart A', 'Flipkart B']);
    expect(byAccount(rows)['Flipkart B']!.length, 2);
    expect(rows.where(isPrinted).length, 1);
    expect(rows.every(isAutoOrder), true);
  });
}
