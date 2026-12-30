import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/expense_logic.dart';

void main() {
  Map<String, dynamic> e(String type, num total,
          {String category = '', String date = '2026-12-10', num gst = 0}) =>
      {
        'type': type,
        'category': category,
        'date': date,
        'total': total,
        if (gst > 0) ...{'billType': gstBill, 'igst': gst, 'myGstin': true},
      };

  test('stock bought is not an expense, and nothing counts twice', () {
    final all = [
      e(stockType, 5000),
      e(packagingType, 118, gst: 18),
      e(otherType, 300, category: 'Ads'),
      e(otherType, 1000, category: 'Rent'),
      e(otherType, 900, category: 'Rent', date: '2026-11-30'),
      {...e(otherType, 50, category: 'Misc'), 'cancelled': true},
    ];
    final got = kharchaForPnl(all, '2026-12', inSales: {'Ads'});
    expect(got.counted, 1118);
    expect(got.skipped, {'Ads': 300});
    expect(kharchaForPnl(all, '2026-12', gstCredit: true).counted, 1400);
  });

  test('month of a sales entry', () {
    expect(monthOfPeriod('Dec 2026'), '2026-12');
    expect(monthOfPeriod('december 2026'), '2026-12');
    expect(monthOfPeriod('2026-01'), '2026-01');
    expect(monthOfPeriod('Q3 2026'), isNull);
  });
}
