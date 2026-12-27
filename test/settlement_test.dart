import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/settlement.dart';

void main() {
  test('reads bank settlement and the price it belongs to', () {
    final got = readSettlement([
      [
        ['Product Title', 'Seller SKU Id', 'MRP', 'Bank Settlement', 'Your Selling Price'],
        ['A thing', 'Sku-1', '399', '201.5', '278'],
        ['No money', 'Sku-2', '399', '', '278'],
      ]
    ]);
    expect(got.keys, ['sku-1']);
    expect(got['sku-1'], (201.5, 278));
  });

  test('another file gives nothing', () {
    expect(
        readSettlement([
          [
            ['SKU', 'Qty'],
            ['a', '1']
          ]
        ]),
        isEmpty);
  });
}
