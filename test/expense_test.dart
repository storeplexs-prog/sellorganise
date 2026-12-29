import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/expense_logic.dart';

Map<String, dynamic> bill([Map<String, dynamic> more = const {}]) => {
      'type': stockType,
      'date': '2026-12-10',
      'supplier': 'Ravi Traders',
      'items': [
        {'name': 'cycle-lock', 'qty': 100, 'rate': 10}
      ],
      'billType': gstBill,
      'gstin': '07ABCDE1234F1Z5',
      'invoiceNo': 'R-55',
      'invoiceDate': '2026-12-10',
      'taxable': 1000,
      'cgst': 90,
      'sgst': 90,
      'total': 1180,
      'payments': [
        {'date': '2026-12-10', 'mode': 'UPI', 'amount': 1180, 'ref': 'UTR1'}
      ],
      ...more,
    };

void main() {
  test('a GST bill paid by UPI is accepted', () {
    expect(expenseProblems(bill()), isEmpty);
    expect(payStatus(bill()), 'Paid');
  });

  test('GSTIN and tax sum are checked', () {
    expect(gstinOk('07ABCDE1234F1Z5'), true);
    expect(gstinOk('07ABCDE1234F1X5'), false);
    expect(expenseProblems(bill({'total': 1181, 'dueDate': '2026-12-20'})),
        hasLength(1));
    expect(expenseProblems(bill({'roundOff': 1, 'total': 1181,
      'dueDate': '2026-12-20'})), isEmpty);
    expect(expenseProblems(bill({'igst': 10, 'total': 1190,
      'dueDate': '2026-12-20'})), ['Use CGST + SGST or IGST, not both.']);
  });

  test('a cash purchase without GST needs no GST fields', () {
    final e = bill({
      'billType': cashBill,
      'gstin': '',
      'invoiceNo': '',
      'noBillReason': 'Small shop, no bill',
      'payments': [
        {'date': '2026-12-10', 'mode': 'Cash', 'amount': 1180}
      ]
    });
    expect(expenseProblems(e), isEmpty);
    expect(gstOf(e), 0);
  });

  test('part payment, then full payment', () {
    final part = bill({
      'payments': [
        {'date': '2026-12-10', 'mode': 'Cash', 'amount': 500}
      ]
    });
    expect(expenseProblems(part),
        ['Choose the due date for the unpaid amount.']);
    expect(payStatus(part), 'Partly Paid');
    expect(balanceOf(part), 680);
    final full = bill({
      'payments': [
        {'date': '2026-12-10', 'mode': 'Cash', 'amount': 500},
        {'date': '2026-12-12', 'mode': 'UPI', 'amount': 680, 'ref': 'U2'}
      ]
    });
    expect(payStatus(full), 'Paid');
    expect(expenseProblems(full), isEmpty);
  });

  test('UPI needs a reference, and payments cannot pass the total', () {
    final e = bill({
      'payments': [
        {'date': '2026-12-10', 'mode': 'UPI', 'amount': 2000}
      ]
    });
    expect(expenseProblems(e), [
      'Enter the reference / UTR number for UPI.',
      'Payments are more than the total.'
    ]);
  });

  test('duplicate invoice or UTR is noticed, not the entry itself', () {
    final saved = [('a', bill())];
    expect(duplicateOf(bill({'supplier': 'ravi traders'}), saved),
        contains('R-55'));
    expect(duplicateOf(bill(), saved, id: 'a'), null);
    expect(duplicateOf(bill({'invoiceNo': 'R-56'}), saved), contains('UTR1'));
    expect(duplicateOf(bill(), [('a', bill({'cancelled': true}))]), null);
  });

  test('month totals leave cancelled entries out and add what is owed', () {
    final t = monthTotals([
      bill(),
      bill({'cancelled': true}),
      bill({'type': otherType, 'category': 'Rent', 'billType': cashBill,
        'total': 500, 'payments': [], 'supplier': 'Owner of shop'}),
    ], '2026-12');
    expect((t.stock, t.other, t.gst, t.online), (1180, 500, 180, 1180));
    expect(t.due, {'Owner of shop': 500});
  });

  test('due soon', () {
    final e = bill({'payments': [], 'dueDate': '2026-12-12'});
    expect(dueSoon(e, DateTime(2026, 12, 9)), true);
    expect(dueSoon(e, DateTime(2026, 12, 1)), false);
  });

  test('a cash purchase with no photo needs a reason', () {
    final e = bill({'billType': cashBill, 'payments': [], 'dueDate': '2027-01-05'});
    expect(expenseProblems(e), ['No bill photo: write a short reason.']);
    expect(expenseProblems(e, billFiles: 1), isEmpty);
    expect(expenseProblems({...e, 'noBillReason': 'Lost'}), isEmpty);
  });

  test('missing bill and payment screenshot are noticed', () {
    expect(billMissing(bill()), true);
    expect(proofMissing(bill()), true);
    final full = bill({
      'bills': [{'path': 'x'}],
      'payments': [
        {'mode': 'UPI', 'amount': 1180, 'proofs': [{'path': 'y'}]}
      ]
    });
    expect(billMissing(full), false);
    expect(proofMissing(full), false);
  });

  test('only JPG, PNG and PDF are taken, and paths stay safe', () {
    expect(fileType([0xFF, 0xD8, 0xFF, 0, 0, 0, 0, 0]), 'image/jpeg');
    expect(fileType('%PDF-1.7'.codeUnits), 'application/pdf');
    expect(fileType('<html>hi</html>'.codeUnits), null);
    expect(filePath('a@b.com', 'e1', '7', '../bill (1).jpg'),
        'purchases/a@b.com/e1/7-.._bill_1_.jpg');
  });
}
