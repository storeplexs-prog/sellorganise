import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/import_orders.dart';

void main() {
  test('a changed print switch counts for its platform only', () {
    final o = printOpts({
      'channel_Meesho (A)': {'printSku': false},
      'channel_Meesho (B)': {'printSku': true, 'printDate': true},
      'channel_Flipkart (A)': {'printShelf': true},
    });
    expect(o['meesho'], {'sku': false, 'date': true, 'shelf': false});
    expect(o['flipkart'], {'sku': true, 'date': false, 'shelf': true});
    expect(o['amazon'], isNull);
  });
}
