import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/app_lock.dart';

void main() {
  final now = DateTime(2026, 12, 28, 12);
  test('a login lasts seven days', () {
    expect(loginExpired(null, now), false);
    expect(loginExpired(now.subtract(const Duration(days: 6)), now), false);
    expect(loginExpired(now.subtract(const Duration(days: 7)), now), true);
  });

  test('easy PINs are refused', () {
    expect(weakPin('1111'), isNotNull);
    expect(weakPin('1234'), isNotNull);
    expect(weakPin('4321'), isNotNull);
    expect(weakPin('2580'), isNull);
  });

  test('only the same PIN matches, and it is not kept as typed', () async {
    final sealed = await sealPin('2580');
    expect(sealed.contains('2580'), false);
    expect(await pinMatches('2580', sealed), true);
    expect(await pinMatches('2581', sealed), false);
    expect(await pinMatches('2580', 'rubbish'), false);
  });
}
