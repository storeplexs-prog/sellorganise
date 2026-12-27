import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../report_runs.dart';
import '../team.dart';
import '../ui.dart';

/// Reports made earlier, ready to download again.
class ReportHistory extends StatelessWidget {
  const ReportHistory({super.key});

  @override
  Widget build(BuildContext context) => AppCard(
        title: 'Report history',
        subtitle: 'The last $reportKeep reports, ready to download again.',
        child: StreamBuilder(
          stream: col('reportRuns')
              .orderBy('at', descending: true)
              .limit(reportKeep)
              .snapshots(),
          builder: (context, snap) {
            if (snap.hasError) return Text('Could not load: ${snap.error}');
            final list = [
              for (final d in snap.data?.docs ?? const [])
                if (d.data()['orders'] != true || seesOrders) d.data()
            ];
            if (list.isEmpty) return const Text('No report yet.');
            return Column(children: [
              for (final r in list)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${r['title']}'),
                  subtitle: Text(
                      '${r['on']} · ${r['criteria']} · ${r['rows']} rows · ${r['by']}'),
                  trailing: r['data'] is Blob
                      ? IconButton(
                          tooltip: 'Download again',
                          icon: const Icon(Icons.download),
                          onPressed: () => giveSheet(context, '${r['file']}',
                              unpackRows((r['data'] as Blob).bytes)))
                      : const Text('Too big to keep'),
                ),
            ]);
          },
        ),
      );
}

/// Reports that are made by themselves.
class ReportSchedules extends StatefulWidget {
  const ReportSchedules({super.key});

  @override
  State<ReportSchedules> createState() => _ReportSchedulesState();
}

class _ReportSchedulesState extends State<ReportSchedules> {
  static const _names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _reports = {
    'sales': 'Sales report',
    'dispatch': 'Dispatch report',
    'returns': 'Returns report',
    'sku-performance': 'SKU performance',
  };

  Future<void> _add() async {
    var file = 'sales';
    var days = 7;
    var time = const TimeOfDay(hour: 9, minute: 0);
    final week = {1, 2, 3, 4, 5, 6, 7};
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: const Text('Schedule a report'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                value: file,
                decoration: const InputDecoration(labelText: 'Report'),
                items: [
                  for (final e in _reports.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value))
                ],
                onChanged: (v) => set(() => file = v ?? file),
              ),
              DropdownButtonFormField<int>(
                value: days,
                decoration: const InputDecoration(labelText: 'Orders of'),
                items: [
                  for (final d in [1, 7, 30, 90])
                    DropdownMenuItem(value: d, child: Text('Last $d days'))
                ],
                onChanged: (v) => set(() => days = v ?? days),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Time: ${time.format(context)}'),
                trailing: const Icon(Icons.schedule),
                onTap: () async {
                  final t = await showTimePicker(
                      context: context, initialTime: time);
                  if (t != null) set(() => time = t);
                },
              ),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (var i = 1; i <= 7; i++)
                  FilterChip(
                      label: Text(_names[i - 1]),
                      selected: week.contains(i),
                      onSelected: (on) =>
                          set(() => on ? week.add(i) : week.remove(i))),
              ]),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed:
                    week.isEmpty ? null : () => Navigator.pop(context, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final clock =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    final now = DateTime.now();
    final passed = !isAfter(clock, now);
    await saveReportPlans([
      ...await loadReportPlans(),
      ReportPlan(
          file: file,
          days: days,
          time: clock,
          week: week.toList()..sort(),
          // A time already gone today starts from the next chosen day.
          lastRun: passed ? ymd(now) : ''),
    ]);
  }

  @override
  Widget build(BuildContext context) => AppCard(
        title: 'Scheduled reports',
        subtitle:
            'Made while the app is open. If it was closed at that time, the report is made when you open it that day.',
        trailing: TextButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Schedule')),
        child: StreamBuilder(
          stream: reportPlansRef().snapshots(),
          builder: (context, snap) {
            final list = [
              for (final m in (snap.data?.data()?['list'] as List?) ?? const [])
                ReportPlan.from(m as Map)
            ];
            if (list.isEmpty) return const Text('Nothing scheduled.');
            return Column(children: [
              for (var i = 0; i < list.length; i++)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(list[i].title),
                  subtitle: Text(
                      '${list[i].time} · ${list[i].week.length == 7 ? 'Every day' : list[i].week.map((d) => _names[d - 1]).join(', ')} · last ${list[i].days} days'),
                  trailing: IconButton(
                      tooltip: 'Remove schedule',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => saveReportPlans([...list]..removeAt(i))),
                ),
            ]);
          },
        ),
      );
}

/// Whether the clock time [hhmm] is still to come today.
bool isAfter(String hhmm, DateTime now) =>
    hhmm.compareTo(
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}') >
    0;
