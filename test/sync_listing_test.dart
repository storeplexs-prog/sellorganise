import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/sync_listing.dart';

void main() {
  test('sync listing only adds SKUs that are not there', () {
    expect(newSkus({'A': 'x', 'b ': 'y', 'c': 'z', '': 'q', 'C': 'w'}, ['a', 'B']),
        {'c': 'z'});
  });
}
