import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/app_lock.dart';

void main() {
  test('only the phone app asks for the PIN again', () {
    final now = DateTime(2026, 12, 29, 22);
    final long = now.subtract(const Duration(hours: 1));
    expect(locksOnReturn(false, long, now), isFalse);
    expect(locksOnReturn(true, long, now), isTrue);
    expect(locksOnReturn(true, now, now), isFalse);
    expect(locksOnReturn(true, null, now), isFalse);
  });
}
