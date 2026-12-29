import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/bill_read.dart';

// Every name and number here is made up.
void main() {
  final now = DateTime(2026, 12, 30);

  test('a GST bill', () {
    final got = readBill('''
SAMPLE PACKERS
GSTIN: 07AAAAA0000A1Z5
Invoice No: SP/25-26/118 Date: 28-12-2026
Buyer GSTIN 09BBBBB0000B1Z2
Sub Total 1,000.00
CGST @ 9% 90.00
SGST @ 9% 90.00
Grand Total 1,180.00
''', myGstin: '09BBBBB0000B1Z2', now: now);
    expect(got, {
      'myGstin': true,
      'gstin': '07AAAAA0000A1Z5',
      'invoiceNo': 'SP/25-26/118',
      'invoiceDate': '2026-12-28',
      'total': 1180.0,
      'taxable': 1000.0,
      'cgst': 90.0,
      'sgst': 90.0,
    });
  });

  test('what is not clear stays empty', () {
    final got = readBill('''
07AAAAA0000A1Z5
09BBBBB0000B1Z2
Sub Total 1000
CGST 90
Total 500
Total 700
''', now: now);
    expect(got, isEmpty);
  });

  test('UTR of a UPI payment', () {
    expect(readUtr('Paid to Sample\n400\nUPI transaction ID\n111122223333'),
        '111122223333');
    expect(readUtr('UTR: ABCDN00000000000000001'), 'ABCDN00000000000000001');
    expect(readUtr('9000000000\nPaid 400'), isNull);
    expect(readUtr('111122223333 and 444455556666'), isNull);
  });
}
