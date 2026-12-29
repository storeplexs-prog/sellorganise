import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/screens/account_page.dart';

void main() {
  test('one rupee credit for each order', () {
    expect(creditsLeft(200000, 0), 200000);
    expect(creditsLeft(200000, 35), 199965);
  });

  test('an order with two items uses one credit', () {
    expect(
        ordersUsed([
          {'orderId': 'A', 'sku': '1'},
          {'orderId': 'A', 'sku': '2'},
          {'orderId': 'B', 'sku': '1'},
          {'orderId': 'ghost'},
        ]),
        2);
  });
}
