import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/expense_zip.dart';

void main() {
  test('bill names are Date_Supplier_InvoiceNo and never repeat', () {
    Map<String, dynamic> e(String supplier, String inv, {bool off = false}) => {
          'date': '2026-12-05',
          'type': 'Stock Purchase',
          'supplier': supplier,
          'invoiceNo': inv,
          'cancelled': off,
          'bills': [
            {'name': 'IMG_1.JPG', 'path': 'x'}
          ],
        };
    final names = caBills([
      e('Test Traders', 'A/12'),
      e('Test Traders', 'A/12'),
      e('', ''),
      e('Gone', '1', off: true),
    ]).map((b) => b.name).toList();
    expect(names, [
      '2026-12-05_Test Traders_A-12.jpg',
      '2026-12-05_Test Traders_A-12_2.jpg',
      '2026-12-05_Stock Purchase_no-invoice.jpg',
    ]);
  });
}
