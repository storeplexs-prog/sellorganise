import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../widgets.dart';
import '../bulk.dart';
import 'ims/common.dart' show pickFrom;
import '../trash.dart';

bool taskDone(Map<String, dynamic> t, String day) {
  if (t['daily'] == true) {
    final d = t['doneDates'];
    return d is List && d.contains(day);
  }
  return t['status'] == 'Done';
}

List<FieldSpec> taskFields(List<String> accounts) => [
      const FieldSpec('title', 'Task', required: true),
      FieldSpec('account', 'Account',
          type: FieldType.choice, options: [allAccounts, ...accounts]),
      const FieldSpec('daily', 'Repeat every day', type: FieldType.check),
      const FieldSpec('date', 'Date (leave empty for every-day tasks)',
          type: FieldType.date),
      const FieldSpec('priority', 'Priority',
          type: FieldType.choice, options: priorities),
      const FieldSpec('status', 'Status',
          type: FieldType.choice, options: taskStatuses),
      const FieldSpec('notes', 'Notes', type: FieldType.multiline),
    ];

Future<void> addOrEditTask(BuildContext context, List<String> accounts,
    {Doc? doc}) async {
  final data = doc?.data();
  final out = await showRecordForm(
    context,
    title: doc == null ? 'New task' : 'Edit task',
    fields: taskFields(accounts),
    initial: data ??
        {
          'date': today(),
          'priority': 'Medium',
          'status': 'To do',
          'account': allAccounts
        },
    onDelete: doc == null ? null : () => trashDocs([doc.reference]),
  );
  if (out == null) return;
  if (out['daily'] == true) out['date'] = null;
  if (doc == null) {
    await col('tasks').add({
      ...out,
      'doneDates': <String>[],
      'createdAt': FieldValue.serverTimestamp(),
    });
  } else {
    await doc.reference.update(out);
  }
}

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  String _view = 'This week';
  String _account = allAccounts;
  bool _showDone = false;
  bool _selecting = false;
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) {
    return AccountsBuilder(builder: (context, accounts) {
      return Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => addOrEditTask(context, accounts),
          icon: const Icon(Icons.add),
          label: const Text('Task'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'Today', label: Text('Today')),
                      ButtonSegment(value: 'This week', label: Text('Week')),
                      ButtonSegment(value: 'All', label: Text('All')),
                    ],
                    selected: {_view},
                    onSelectionChanged: (v) => setState(() => _view = v.first),
                  ),
                  _AccountFilter(
                    accounts: accounts,
                    value: _account,
                    onChanged: (v) => setState(() => _account = v),
                  ),
                  FilterChip(
                    label: const Text('Show done'),
                    selected: _showDone,
                    onSelected: (v) => setState(() => _showDone = v),
                  ),
                  FilterChip(
                    label: const Text('Select'),
                    selected: _selecting,
                    onSelected: (v) => setState(() {
                      _selecting = v;
                      _picked.clear();
                    }),
                  ),
                ],
              ),
            ),
            Expanded(
              child: QueryList(
                query: col('tasks'),
                builder: (context, docs) => _list(context, docs, accounts),
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _list(BuildContext context, List<Doc> docs, List<String> accounts) {
    final now = DateTime.now();
    final t0 = today();
    final weekEnd = ymd(now.add(const Duration(days: 6)));

    final daily = <Doc>[];
    final overdue = <Doc>[];
    final noDate = <Doc>[];
    final byDate = <String, List<Doc>>{};

    for (final d in docs) {
      final t = d.data();
      if (_account != allAccounts && s(t['account']) != _account) continue;
      final done = taskDone(t, t0);
      if (done && !_showDone) continue;
      if (t['daily'] == true) {
        daily.add(d);
        continue;
      }
      final date = s(t['date']);
      if (date.isEmpty) {
        if (_view == 'All') noDate.add(d);
        continue;
      }
      if (date.compareTo(t0) < 0 && !done && _view != 'All') {
        overdue.add(d);
        continue;
      }
      final inView = switch (_view) {
        'Today' => date == t0,
        'This week' => date.compareTo(t0) >= 0 && date.compareTo(weekEnd) <= 0,
        _ => true,
      };
      if (inView) byDate.putIfAbsent(date, () => []).add(d);
    }

    int byPriority(Doc a, Doc b) => priorities
        .indexOf(s(a.data()['priority']))
        .compareTo(priorities.indexOf(s(b.data()['priority'])));

    final sections = <(String, List<Doc>)>[
      if (overdue.isNotEmpty) ('Overdue', overdue..sort(byPriority)),
      if (daily.isNotEmpty) ('Every day', daily..sort(byPriority)),
      for (final k in (byDate.keys.toList()..sort()))
        (
          k == t0 ? 'Today · ${dayFmt.format(DateTime.parse(k))}' : dayFmt.format(DateTime.parse(k)),
          byDate[k]!..sort(byPriority)
        ),
      if (noDate.isNotEmpty) ('No date', noDate),
    ];

    if (sections.isEmpty) {
      return const Center(child: Text('No tasks here. Tap + Task to add one.'));
    }

    final view = ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        for (final sec in sections) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(sec.$1,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: sec.$1 == 'Overdue'
                        ? Colors.red
                        : Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.bold)),
          ),
          for (final d in sec.$2) _tile(context, d, t0, accounts),
        ],
      ],
    );
    if (!_selecting) return view;

    Future<bool> done(List<Doc> rows) async {
      await writeMany(
          rows.where((d) => d.data()['daily'] == true).map((d) => d.reference),
          {'doneDates': FieldValue.arrayUnion([t0])});
      await writeMany(
          rows.where((d) => d.data()['daily'] != true).map((d) => d.reference),
          {'status': 'Done'});
      return true;
    }

    return Column(children: [
      BulkBar<Doc>(
        rows: [for (final sec in sections) ...sec.$2],
        keyOf: (d) => d.id,
        picked: _picked,
        onChanged: () => setState(() {}),
        actions: [
          BulkAction('Mark done', Icons.check, done),
          BulkAction('Priority', Icons.flag_outlined, (r) async {
            final v = await pickFrom(context, 'Priority for ${r.length} tasks',
                {for (final x in priorities) x: ''});
            if (v == null) return false;
            await writeMany(r.map((d) => d.reference), {'priority': v});
            return true;
          }),
          BulkAction('Delete', Icons.delete_outline, (r) async {
            if (!await confirm(
                context, 'Delete ${r.length} tasks? You can restore them from Settings.')) {
              return false;
            }
            await writeMany(r.map((d) => d.reference), null);
            return true;
          }),
        ],
      ),
      Expanded(child: view),
    ]);
  }

  Widget _tile(BuildContext context, Doc d, String t0, List<String> accounts) {
    final t = d.data();
    final done = taskDone(t, t0);
    final status = s(t['status']);
    final sub = [
      s(t['account']),
      if (status == 'In progress' && t['daily'] != true) 'In progress',
      if (s(t['notes']).isNotEmpty) s(t['notes']),
    ].join(' · ');
    return ListTile(
      leading: Checkbox(
        value: _selecting ? _picked.contains(d.id) : done,
        onChanged: (v) async {
          if (_selecting) {
            setState(() => v == true ? _picked.add(d.id) : _picked.remove(d.id));
            return;
          }
          if (t['daily'] == true) {
            await d.reference.update({
              'doneDates': v == true
                  ? FieldValue.arrayUnion([t0])
                  : FieldValue.arrayRemove([t0])
            });
          } else {
            await d.reference.update({'status': v == true ? 'Done' : 'To do'});
          }
        },
      ),
      title: Text(
        s(t['title']),
        style: done
            ? const TextStyle(decoration: TextDecoration.lineThrough)
            : null,
      ),
      subtitle: sub.isEmpty
          ? null
          : Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing:
          Pill(s(t['priority']), priorityColor(s(t['priority']))),
      onTap: () => addOrEditTask(context, accounts, doc: d),
    );
  }
}

class _AccountFilter extends StatelessWidget {
  const _AccountFilter(
      {required this.accounts, required this.value, required this.onChanged});
  final List<String> accounts;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final opts = [allAccounts, ...accounts];
    return DropdownButton<String>(
      value: opts.contains(value) ? value : allAccounts,
      items: opts
          .map((o) => DropdownMenuItem(value: o, child: Text(o)))
          .toList(),
      onChanged: (v) => onChanged(v ?? allAccounts),
    );
  }
}

/// Account filter used by other screens too.
class AccountFilter extends _AccountFilter {
  const AccountFilter(
      {required super.accounts, required super.value, required super.onChanged});
}
