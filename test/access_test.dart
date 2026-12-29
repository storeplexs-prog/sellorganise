import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/password_age.dart';
import 'package:sellorganise/team.dart';

void main() {
  test('staff see only their parts', () {
    expect(allowed('Orders', admin: false, parts: ['Inventory']), isFalse);
    expect(allowed('Inventory', admin: false, parts: ['Inventory']), isTrue);
    expect(allowed('Orders', admin: true, parts: ['Inventory']), isTrue);
    expect(allowed('Orders', admin: false), isTrue);
  });

  test('some things are off until an admin gives them', () {
    expect(allowed('Channels', admin: false), isFalse);
    expect(allowed('Clear data', admin: false), isFalse);
    expect(allowed('Backup & restore', admin: false, parts: ['Backup & restore']), isTrue);
    expect(allowed('Cancel orders', admin: false, parts: ['Orders']), isFalse);
    expect(allowed('Listings', admin: false, parts: ['Listings']), isTrue);
    expect(allowed('Channels', admin: true), isTrue);
  });

  test('a password expires after a year', () {
    final now = DateTime(2027, 1, 1);
    expect(passwordTooOld(null, now), isFalse);
    expect(passwordTooOld(DateTime(2026, 6, 1), now), isFalse);
    expect(passwordTooOld(DateTime(2025, 12, 1), now), isTrue);
  });

  test('weak passwords are refused', () {
    expect(weakPassword('short1!A'), isNotNull);
    expect(weakPassword('alllowercase123'), isNotNull);
    expect(weakPassword('Good-Passw0rd!'), isNull);
  });
}
