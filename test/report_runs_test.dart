import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/report_runs.dart';
import 'package:sellorganise/screens/business_page.dart';

void main() {
  test('report rows pack and come back', () {
    final rows = [
      ['SKU', 'Orders'],
      ['A', 2],
      ['B', null],
    ];
    expect(unpackRows(packRows(rows)!), rows);
  });

  test('a report plan keeps its settings', () {
    final p = ReportPlan.from(
        const ReportPlan(file: 'sales', days: 30, time: '18:30', week: [1, 5])
            .toMap());
    expect((p.file, p.days, p.time), ('sales', 30, '18:30'));
    expect(p.week, [1, 5]);
    expect(p.title, 'Sales report');
    expect(p.ran('2026-12-27').lastRun, '2026-12-27');
  });

  test('GSTIN shape', () {
    expect(gstinError(''), isNull);
    expect(gstinError('07abcde1234f1z5'), isNull);
    expect(gstinError('123'), isNotNull);
  });
}
