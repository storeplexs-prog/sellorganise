import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/screens/account_page.dart';

void main() {
  test('one rupee credit for each order', () {
    expect(creditsLeft(200000, 0), 200000);
    expect(creditsLeft(200000, 35), 199965);
  });
}
