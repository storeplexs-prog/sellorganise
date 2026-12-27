import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/label_docs.dart';

void main() {
  test('each order finds its saved label by any of its keys', () {
    final found = matchLabels([
      'od123',
      'XY9'
    ], [
      {
        'orderId': 'OD123',
        'keys': ['OD123', 'FMPC1']
      }
    ]);
    expect(found.keys, ['od123']);
  });
}
