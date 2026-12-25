import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/data.dart' as data;
import 'package:sellorganise/import_orders.dart';
import 'package:sellorganise/ims/order_logic.dart';
import 'package:sellorganise/report_import.dart';

void main() {
  test('knows which panel made a report', () {
    expect(guessPlatform([[['Sub Order No', 'SKU']]]), 'Meesho');
    expect(guessPlatform([[['order_item_id', 'order_id', 'fsn']]]), 'Flipkart');
    expect(guessPlatform([[['amazon-order-id', 'order-item-id', 'asin']]]),
        'Amazon');
    expect(guessPlatform([[['Order ID']]]), '');
  });

  test('picks the account from the linked SKUs, else asks', () {
    const accounts = ['Meesho (A)', 'Meesho (B)', 'Flipkart (A)'];
    const rows = [OrderRow('1', 'lock', 1)];
    expect(guessAccount('Flipkart', rows, accounts, {}), 'Flipkart (A)');
    expect(
        guessAccount('Meesho', rows, accounts, {
          'Meesho (B)': {'lock'}
        }),
        'Meesho (B)');
    expect(guessAccount('Meesho', rows, accounts, {}), '');
  });

  test('a second upload adds nothing, old sent orders take no stock', () async {
    data.db = FakeFirebaseFirestore();
    const rows = [
      OrderRow('OLD', 'lock', 1, date: '2026-12-01', status: 'Shipped'),
      OrderRow('NEW', 'lock', 1, date: '2026-12-25', status: 'Shipped'),
    ];
    expect(await saveOrders(rows, 'Meesho', stockFrom: '2026-12-25'), (2, 0));
    expect(await saveOrders(rows, 'Meesho', stockFrom: '2026-12-25'), (0, 0));
    final got = {
      for (final d in (await data.db.collection('orders').get()).docs)
        d.data()['orderId']: d.data()['stockMove']
    };
    expect(got, {'OLD': 'out', 'NEW': null});
  });
}
