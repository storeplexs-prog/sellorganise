import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/screens/sales_page.dart';

void main() {
  test('sales are split by marketplace and account', () {
    Map<String, dynamic> line(String id, String account, num amount,
            {String status = 'Pending', String date = '2026-12-28'}) =>
        {
          'orderId': id,
          'sku': 'A',
          'account': account,
          'amount': amount,
          'qty': 1,
          'status': status,
          'date': date,
        };
    final r = SalesReport([
      line('1', 'Flipkart (One)', 100),
      line('1', 'Flipkart (One)', 100), // the same line twice
      line('2', 'Flipkart (Two)', 50),
      line('3', 'Meesho (One)', 0),
      line('4', 'Meesho (One)', 70, status: 'Cancelled'),
      line('5', 'Meesho (One)', 70, date: '2026-12-01'),
    ], '2026-12-28', '2026-12-28');
    expect(r.total.orders, 3);
    expect(r.total.money, 150);
    expect(r.total.unpriced, 1);
    expect(r.platforms['Flipkart']!.orders, 2);
    expect(r.accounts['Flipkart']!['Flipkart (Two)']!.money, 50);
    expect(r.platforms['Meesho']!.orders, 1);
  });
}
