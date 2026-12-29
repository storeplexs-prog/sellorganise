import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';
import '../ims/files.dart';
import '../processor.dart';
import '../widgets.dart';
import 'order_reports_page.dart';
import 'processor_page.dart' show clockText;

/// Days of orders a daily report has.
const dailyDays = 30;

bool _busy = false;

/// Saves the chosen report once a day, after the chosen time, on this device
/// and any other where the app is open first.
Future<void> runDailyReport(BuildContext context) async {
  if (_busy) return;
  _busy = true;
  try {
    final ref = col('settings').doc('dailyReport');
    final m = (await ref.get()).data();
    if (m == null || m['on'] != true) return;
    final now = DateTime.now();
    if (!isDue(s(m['time']), const [1, 2, 3, 4, 5, 6, 7], s(m['lastRun']), now)) {
      return;
    }
    final report = orderReports(dailyDays)
        .where((r) => r.$2 == s(m['report']))
        .firstOrNull;
    if (report == null) return;
    await ref.update({'lastRun': ymd(now)});
    final from = ymd(now.subtract(const Duration(days: dailyDays - 1)));
    final got =
        await col('orders').where('date', isGreaterThanOrEqualTo: from).get();
    final rows = report.$3([
      for (final d in got.docs)
        if (!isGhost(d.data())) d.data()
    ]);
    if (rows.length < 2 || !context.mounted) return;
    await giveSheet(context, '${report.$2}-${today()}.xlsx', rows);
  } catch (e) {
    debugPrint('Daily report: $e');
  } finally {
    _busy = false;
  }
}

class DailyReportCard extends StatefulWidget {
  const DailyReportCard({super.key, required this.reports});

  /// file name -> title
  final Map<String, String> reports;

  @override
  State<DailyReportCard> createState() => _DailyReportCardState();
}

class _DailyReportCardState extends State<DailyReportCard> {
  bool _on = false;
  String _time = '18:00', _report = 'sales', _lastRun = '';

  @override
  void initState() {
    super.initState();
    col('settings').doc('dailyReport').get().then((d) {
      final m = d.data();
      if (m == null || !mounted) return;
      setState(() {
        _on = m['on'] == true;
        _time = s(m['time']).isEmpty ? _time : s(m['time']);
        _report = widget.reports.containsKey(m['report'])
            ? s(m['report'])
            : _report;
        _lastRun = s(m['lastRun']);
      });
    }).catchError((Object e) {
      if (mounted) toast(context, 'Could not load: $e');
    });
  }

  Future<void> _save() async {
    setState(() {});
    try {
      await col('settings').doc('dailyReport').set(
          {'on': _on, 'time': _time, 'report': _report, 'lastRun': _lastRun});
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    }
  }

  @override
  Widget build(BuildContext context) => AppCard(
        title: 'Daily report',
        subtitle: 'Saves the file once a day while the app is open on PC or '
            'web, with the last $dailyDays days.',
        trailing: Switch(
            value: _on,
            onChanged: (v) {
              _on = v;
              _save();
            }),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in widget.reports.entries)
            ChoiceChip(
                label: Text(e.value),
                selected: _report == e.key,
                onSelected: (_) {
                  _report = e.key;
                  _save();
                }),
          OutlinedButton.icon(
              onPressed: () async {
                final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(
                        hour: int.parse(_time.split(':')[0]),
                        minute: int.parse(_time.split(':')[1])));
                if (t == null) return;
                _time = clockText(t);
                _lastRun = '';
                _save();
              },
              icon: const Icon(Icons.schedule, size: 18),
              label: Text('At $_time')),
        ]),
      );
}
