import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/screens/connection_warning.dart';

void main() {
  test('only failing or stopped accounts of the last day are warned about', () {
    final now = DateTime(2026, 12, 29, 12);
    Map<String, dynamic> r(String a, bool ok, Duration ago) =>
        {'account': a, 'ok': ok, 'at': now.subtract(ago)};
    expect(
        failingAccounts([
          r('Good', true, const Duration(minutes: 3)),
          r('Bad', false, const Duration(minutes: 3)),
          r('Stopped', true, const Duration(hours: 2)),
          r('Removed', false, const Duration(days: 3)),
          {'account': 'Never', 'ok': false},
        ], now, (v) => v as DateTime?),
        ['Bad', 'Stopped']);
  });
}
