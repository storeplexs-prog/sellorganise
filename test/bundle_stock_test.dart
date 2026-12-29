import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/logic.dart';

void main() {
  Msku item(String code, num good) => Msku.fromMap(code, {
        'inv': {
          'Main': {'good': good, 'bad': 0}
        }
      });

  test('a bundle shows what its items can make, and what orders hold', () {
    final pair = Msku.fromMap('2LOCK', {
      'parts': {'lock': 2}
    });
    final all = {'lock': item('lock', 413), '2LOCK': pair};
    expect(bundleStock(pair, all, const {}), (206, 0));
    expect(bundleStock(pair, all, const {'lock': 4}), (206, 2));
  });
}
