import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'data.dart';
import 'ims/store.dart' show myName;
import 'processor.dart' show isDue;
import 'screens/order_reports_page.dart' show orderReports;

/// Most reports kept in the history; older ones are removed.
const reportKeep = 50;

/// Rows packed small. Null when too big for one record.
Uint8List? packRows(List<List<Object?>> rows) {
  final out = GZipEncoder().encode(utf8.encode(jsonEncode(rows,
      toEncodable: (v) => '$v')));
  if (out == null || out.length > 900000) return null;
  return Uint8List.fromList(out);
}

List<List<Object?>> unpackRows(List<int> packed) => [
      for (final r
          in jsonDecode(utf8.decode(GZipDecoder().decodeBytes(packed))) as List)
        List<Object?>.from(r as List)
    ];

/// Keeps a made report so it can be downloaded again. The same [id] is
/// written only once, so two open devices do not list a schedule twice.
Future<void> saveReportRun(
    String title, String file, String criteria, List<List<Object?>> rows,
    {String? id, bool orders = false}) async {
  final runs = col('reportRuns');
  final data = packRows(rows);
  await (id == null ? runs.doc() : runs.doc(id)).set({
    'title': title,
    'file': '$file-${today()}.xlsx',
    'criteria': criteria,
    'orders': orders,
    'by': myName(),
    'on': today(),
    'at': Timestamp.now(),
    'rows': rows.length - 1,
    if (data != null) 'data': Blob(data),
  });
  final old = await runs.orderBy('at', descending: true).get();
  for (final d in old.docs.skip(reportKeep)) {
    await d.reference.delete();
  }
}

/// The rows of an order report for the last [days] days.
Future<List<List<Object?>>> orderReportRows(String file, int days) async {
  final from = ymd(DateTime.now().subtract(Duration(days: days - 1)));
  final got =
      await col('orders').where('date', isGreaterThanOrEqualTo: from).get();
  final report = orderReports(days).firstWhere((r) => r.$2 == file);
  return report.$3([
    for (final d in got.docs)
      if (!isGhost(d.data())) d.data()
  ]);
}

/// A report made by itself at a set time on chosen days.
class ReportPlan {
  const ReportPlan(
      {required this.file,
      this.days = 7,
      this.time = '09:00',
      this.week = const [1, 2, 3, 4, 5, 6, 7],
      this.lastRun = ''});

  final String file, time, lastRun;
  final int days;
  final List<int> week;

  static ReportPlan from(Map m) => ReportPlan(
      file: '${m['file']}',
      days: (m['days'] as num?)?.toInt() ?? 7,
      time: '${m['time'] ?? '09:00'}',
      week: [for (final d in (m['week'] as List?) ?? const []) (d as num).toInt()],
      lastRun: '${m['lastRun'] ?? ''}');

  Map<String, dynamic> toMap() => {
        'file': file,
        'days': days,
        'time': time,
        'week': week,
        'lastRun': lastRun,
      };

  ReportPlan ran(String day) => from({...toMap(), 'lastRun': day});

  String get title => orderReports(days)
      .firstWhere((r) => r.$2 == file, orElse: () => (file, file, (_) => []))
      .$1;
}

DocumentReference<Map<String, dynamic>> reportPlansRef() =>
    col('settings').doc('reportPlans');

Future<List<ReportPlan>> loadReportPlans() async => [
      for (final m
          in ((await reportPlansRef().get()).data()?['list'] as List?) ??
              const [])
        ReportPlan.from(m as Map)
    ];

Future<void> saveReportPlans(List<ReportPlan> list) =>
    reportPlansRef().set({'list': [for (final p in list) p.toMap()]});

/// Makes every report whose time has come. Runs while the app is open.
Future<void> runDueReports([DateTime? clock]) async {
  final now = clock ?? DateTime.now();
  final list = await loadReportPlans();
  for (var i = 0; i < list.length; i++) {
    final p = list[i];
    if (!isDue(p.time, p.week, p.lastRun, now)) continue;
    final rows = await orderReportRows(p.file, p.days);
    await saveReportRun(
        p.title, p.file, 'Scheduled ${p.time} · last ${p.days} days', rows,
        id: '${p.file}-${p.days}-${ymd(now)}-${p.time.replaceAll(':', '')}',
        orders: true);
    list[i] = p.ran(ymd(now));
    await saveReportPlans(list);
  }
}
