import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';
import '../processor.dart';
import '../widgets.dart';

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String clockText(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// The auto processor's timed runs.
class SchedulesCard extends StatefulWidget {
  const SchedulesCard({super.key});

  @override
  State<SchedulesCard> createState() => _SchedulesCardState();
}

class _SchedulesCardState extends State<SchedulesCard> {
  List<Schedule> _list = [];
  bool _loaded = false;
  final _emails = TextEditingController();

  @override
  void dispose() {
    _emails.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    col('settings').doc('scheduleMail').get().then((d) {
      if (mounted) _emails.text = s(d.data()?['emails']);
    }).catchError((Object e) => debugPrint('Schedule emails: $e'));
    col('settings').doc('schedules').get().then((d) {
      if (!mounted) return;
      setState(() {
        _list = [
          for (final m in (d.data()?['list'] as List?) ?? const [])
            Schedule.from(m as Map)
        ];
        _loaded = true;
      });
    }).catchError((Object e) {
      if (mounted) toast(context, 'Could not load: $e');
    });
  }

  Future<void> _save() async {
    setState(() {});
    try {
      await col('settings')
          .doc('schedules')
          .set({'list': [for (final x in _list) x.toMap()]});
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    }
  }

  void _change(int i, Map<String, dynamic> v) {
    _list[i] = Schedule.from({..._list[i].toMap(), ...v});
    _save();
  }

  Future<void> _add() async {
    final t = await showTimePicker(
        context: context, initialTime: const TimeOfDay(hour: 9, minute: 0));
    if (t == null || !mounted) return;
    final time = clockText(t);
    final now = DateTime.now();
    // A time that has passed today starts from tomorrow.
    _list.add(Schedule(
        time: time,
        lastRun: clockText(TimeOfDay.fromDateTime(now)).compareTo(time) >= 0
            ? ymd(now)
            : ''));
    _save();
  }

  @override
  Widget build(BuildContext context) => AppCard(
        title: 'Schedules',
        subtitle: 'Runs at these times while the app is open. If it was '
            'closed then, it runs when you open it that day.',
        child: AccountsBuilder(
          builder: (context, accounts) =>
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _emails,
              decoration: const InputDecoration(
                  labelText: 'Email after each run (team emails, comma between)',
                  helperText: 'Press Enter to save'),
              onSubmitted: (v) async {
                await col('settings')
                    .doc('scheduleMail')
                    .set({'emails': v.trim()});
                if (context.mounted) toast(context, 'Saved');
              },
            ),
            for (final (i, x) in _list.indexed)
              ExpansionTile(
                key: ValueKey('$i-${x.time}'),
                tilePadding: EdgeInsets.zero,
                title: Text('Schedule ${i + 1}: ${x.time}'),
                subtitle: Text([
                  x.days.length == 7
                      ? 'Every day'
                      : x.days.map((d) => _dayNames[d - 1]).join(', '),
                  x.accounts.isEmpty
                      ? 'All accounts'
                      : x.accounts.join(', '),
                ].join(' · ')),
                trailing:
                    Switch(value: x.on, onChanged: (v) => _change(i, {'on': v})),
                children: [
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (var d = 1; d <= 7; d++)
                      FilterChip(
                          label: Text(_dayNames[d - 1]),
                          selected: x.days.contains(d),
                          onSelected: (v) => _change(i, {
                                'days': [
                                  ...x.days.where((y) => y != d),
                                  if (v) d
                                ]..sort()
                              })),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final a in accounts)
                      FilterChip(
                          label: Text(a),
                          selected: x.accounts.contains(a),
                          onSelected: (v) => _change(i, {
                                'accounts': [
                                  ...x.accounts.where((y) => y != a),
                                  if (v) a
                                ]
                              })),
                  ]),
                  for (final (key, label, value) in [
                    ('todayOnly', 'Only orders dated up to today', x.todayOnly),
                    ('pick', 'Also mark them picked', x.pick),
                    ('pack', 'Also mark them packed (takes stock out)', x.pack),
                    ('manifest', 'Also pack and add to manifest', x.manifest),
                  ])
                    SwitchListTile(
                        dense: true,
                        value: value,
                        title: Text(label),
                        onChanged: (v) => _change(i, {key: v})),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                        onPressed: () {
                          _list.removeAt(i);
                          _save();
                        },
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Delete schedule')),
                  ),
                ],
              ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
                onPressed: _loaded ? _add : null,
                icon: const Icon(Icons.add),
                label: const Text('Add schedule')),
          ]),
        ),
      );
}
