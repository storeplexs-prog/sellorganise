import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../otp.dart' show mailService;
import '../processor.dart';
import '../ui.dart';
import '../widgets.dart';
import 'run_history_card.dart';

/// Timed and manual auto processing, with the history of runs.
class ProcessorPage extends StatelessWidget {
  const ProcessorPage({super.key});

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(20), children: [
        AppCard(
          title: 'Auto Process Orders',
          subtitle: 'Flipkart orders are packed (label made) on the panel; with '
              'Manifest they are also marked ready to dispatch. Schedules run '
              'with the PC off too.',
          child: Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton.icon(
                onPressed: () => showDialog<void>(
                    context: context, builder: (_) => const _NowDialog()),
                icon: const Icon(Icons.play_arrow, size: 18),
                label: const Text('Auto Process Now')),
            OutlinedButton.icon(
                onPressed: () => showDialog<void>(
                    context: context, builder: (_) => const _Preferences()),
                icon: const Icon(Icons.settings, size: 18),
                label: const Text('Processing Preferences')),
          ]),
        ),
        const SizedBox(height: 12),
        RunHistoryCard(
            onReattempt: () => showDialog<void>(
                context: context, builder: (_) => const _NowDialog())),
      ]);
}

/// Channels, ship-by, manifest and the live count, used by both dialogs.
class _Choices extends StatelessWidget {
  const _Choices(
      {super.key,
      required this.accounts,
      required this.sla,
      required this.pack,
      required this.manifest,
      required this.onChanged});

  final List<String> accounts;
  final String sla;
  final bool pack, manifest;
  final void Function(Map<String, dynamic> change) onChanged;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Channels to auto process',
            style: TextStyle(fontWeight: FontWeight.w700)),
        AccountsBuilder(
          builder: (context, all) => Wrap(spacing: 6, runSpacing: 6, children: [
            FilterChip(
                label: const Text('All channels'),
                selected: accounts.isEmpty,
                onSelected: (_) => onChanged({'accounts': <String>[]})),
            for (final a in all)
              FilterChip(
                  label: Text(a),
                  selected: accounts.contains(a),
                  onSelected: (v) => onChanged({
                        'accounts': [
                          ...accounts.where((x) => x != a),
                          if (v) a
                        ]
                      })),
          ]),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey('sla-$sla'),
          initialValue: slaNames.containsKey(sla) ? sla : '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'SLA criteria'),
          items: [
            for (final e in slaNames.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value))
          ],
          onChanged: (v) => onChanged({'sla': v ?? ''}),
        ),
        CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: pack || manifest,
            title: const Text('Mark packed (picklist is always made)'),
            onChanged: manifest ? null : (v) => onChanged({'pack': v == true})),
        CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: manifest,
            title: const Text('Manifest: ready to dispatch on Flipkart'),
            subtitle: const Text(
                'Off: Flipkart orders are only packed and their label is kept '
                'ready to download.'),
            onChanged: (v) => onChanged({'manifest': v == true})),
      ]);
}

/// 'Orders to be auto-processed: N' for the rules being chosen.
class _Count extends StatelessWidget {
  const _Count(this.rules);
  final AutoRules rules;

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: previewProcessor(rules),
        builder: (context, snap) => Text(
            snap.hasError
                ? 'Could not count: ${snap.error}'
                : !snap.hasData
                    ? 'Counting orders…'
                    : 'Orders to be auto-processed: '
                        '${snap.data!.$2.changes.length}'
                        '${snap.data!.$2.held.isEmpty ? '' : ' (${snap.data!.$2.held.length} held: SKU or stock)'}',
            style: const TextStyle(fontWeight: FontWeight.w800)),
      );
}

class _NowDialog extends StatefulWidget {
  const _NowDialog();

  @override
  State<_NowDialog> createState() => _NowDialogState();
}

class _NowDialogState extends State<_NowDialog> {
  List<String> _accounts = [];
  String _sla = '';
  int _limit = 0;
  bool _pack = false, _manifest = false, _busy = false;
  final _emails = TextEditingController();

  @override
  void dispose() {
    _emails.dispose();
    super.dispose();
  }

  AutoRules get _rules => AutoRules(
      on: true,
      accounts: _accounts,
      sla: _sla,
      limit: _limit,
      pack: _pack || _manifest,
      manifest: _manifest,
      label: true);

  Future<void> _process() async {
    setState(() => _busy = true);
    try {
      final r = await runProcessor(_rules);
      final emails = _emails.text.trim();
      if (emails.isNotEmpty &&
          (r.changes.isNotEmpty || r.held.isNotEmpty)) {
        await mailService({
          'action': 'notify',
          'emails': emails,
          'processed': r.changes.length,
          'held': r.held.length,
          'time': TimeOfDay.now().format(context),
        });
      }
      if (!mounted) return;
      toast(context,
          'Processed ${r.changes.length}, held ${r.held.length} orders');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, 'Could not run: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Auto Process Orders'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Choices(
                      accounts: _accounts,
                      sla: _sla,
                      pack: _pack,
                      manifest: _manifest,
                      onChanged: (c) => setState(() {
                            _accounts = (c['accounts'] as List<String>?) ??
                                _accounts;
                            _sla = (c['sla'] as String?) ?? _sla;
                            _pack = (c['pack'] as bool?) ?? _pack;
                            _manifest = (c['manifest'] as bool?) ?? _manifest;
                          })),
                  TextField(
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Picklist size limit (empty = all)'),
                      onChanged: (v) => setState(
                          () => _limit = int.tryParse(v.trim()) ?? 0)),
                  TextField(
                      controller: _emails,
                      decoration: const InputDecoration(
                          labelText: 'Additional emails to notify')),
                  const SizedBox(height: 14),
                  _Count(_rules),
                ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _busy ? null : _process,
              child: Text(_busy ? 'Working…' : 'Process')),
        ],
      );
}

class _Preferences extends StatefulWidget {
  const _Preferences();

  @override
  State<_Preferences> createState() => _PreferencesState();
}

class _PreferencesState extends State<_Preferences> {
  static const _days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  List<Schedule> _list = [];
  int _at = 0;
  bool _enabled = true, _instant = false, _loaded = false, _guard = true;
  AutoRules _rules = const AutoRules();

  @override
  void initState() {
    super.initState();
    Future.wait([
      col('settings').doc('schedules').get(),
      col('settings').doc('processor').get(),
      col('settings').doc('labelPrefs').get(),
    ]).then((d) {
      if (!mounted) return;
      setState(() {
        _list = [
          for (final m in (d[0].data()?['list'] as List?) ?? const [])
            Schedule.from(m as Map)
        ];
        _enabled = d[0].data()?['enabled'] != false;
        _rules = AutoRules.from(d[1].data());
        _instant = (d[0].data()?['instant'] as Map?)?['on'] == true;
        _guard = d[2].data()?['guard'] != false;
        _loaded = true;
      });
    }).catchError((Object e) {
      if (mounted) toast(context, 'Could not load: $e');
    });
  }

  void _change(Map<String, dynamic> v) => setState(() =>
      _list[_at] = Schedule.from({..._list[_at].toMap(), ...v}));

  /// A time that has passed today starts from tomorrow.
  String _ran(String time) => clockText(TimeOfDay.now()).compareTo(time) >= 0
      ? ymd(DateTime.now())
      : '';

  Future<void> _add() async {
    final t = await showTimePicker(
        context: context, initialTime: const TimeOfDay(hour: 9, minute: 0));
    if (t == null || !mounted) return;
    final time = clockText(t);
    setState(() {
      _list.add(Schedule(time: time, lastRun: _ran(time)));
      _at = _list.length - 1;
    });
  }

  Future<void> _time() async {
    final p = _list[_at].time.split(':');
    final t = await showTimePicker(
        context: context,
        initialTime:
            TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])));
    if (t == null || !mounted) return;
    final time = clockText(t);
    _change({'time': time, 'lastRun': _ran(time)});
  }

  Future<void> _save() async {
    try {
      await col('settings').doc('schedules').set({
        'enabled': _enabled,
        'list': [for (final x in _list) x.toMap()],
        // Read by the cloud sync, so it works with the PC off.
        'instant': {'on': _instant, 'accounts': _rules.accounts}
      }, SetOptions(merge: true));
      await col('settings').doc('processor').set(AutoRules(
              on: false,
              pick: _rules.pick,
              pack: _rules.pack,
              accounts: _rules.accounts)
          .toMap());
      await col('settings')
          .doc('labelPrefs')
          .set({'guard': _guard}, SetOptions(merge: true));
      if (!mounted) return;
      toast(context, 'Saved');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final x = _at < _list.length ? _list[_at] : null;
    return AlertDialog(
      title: const Text('Processing Preferences'),
      content: SizedBox(
        width: 520,
        child: !_loaded
            ? const LinearProgressIndicator()
            : SingleChildScrollView(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Auto process orders on schedule'),
                          value: _enabled,
                          onChanged: (v) => setState(() => _enabled = v)),
                      SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Process each new order at once'),
                          subtitle: const Text(
                              'Flipkart orders are packed and marked ready to '
                              'dispatch as they arrive, with the PC off too. '
                              'Upcoming orders wait for their day.'),
                          value: _instant,
                          onChanged: (v) => setState(() => _instant = v)),
                      SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                              'Mark downloaded labels and warn on reprint'),
                          value: _guard,
                          onChanged: (v) => setState(() => _guard = v)),
                      const Divider(),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final (i, y) in _list.indexed)
                          ChoiceChip(
                              label: Text('Schedule ${i + 1} - ${y.time}'),
                              selected: i == _at,
                              onSelected: (_) => setState(() => _at = i)),
                        ActionChip(
                            avatar: const Icon(Icons.add, size: 18),
                            label: const Text('Add New Schedule'),
                            onPressed: _add),
                      ]),
                      if (x != null) ...[
                        SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Active'),
                            value: x.on,
                            onChanged: (v) => _change({'on': v})),
                        OutlinedButton.icon(
                            onPressed: _time,
                            icon: const Icon(Icons.schedule, size: 18),
                            label: Text('Schedule time: ${x.time}')),
                        const SizedBox(height: 12),
                        _Choices(
                            key: ValueKey('choices-$_at'),
                            accounts: x.accounts,
                            sla: x.sla,
                            pack: x.pack,
                            manifest: x.manifest,
                            onChanged: _change),
                        TextFormField(
                            key: ValueKey('mail-$_at'),
                            initialValue: x.emails,
                            decoration: const InputDecoration(
                                labelText: 'Additional emails to notify'),
                            onChanged: (v) => _change({'emails': v.trim()})),
                        const SizedBox(height: 12),
                        const Text('Days of the week'),
                        const SizedBox(height: 6),
                        Wrap(spacing: 4, runSpacing: 4, children: [
                          for (var d = 1; d <= 7; d++)
                            ChoiceChip(
                                showCheckmark: false,
                                label: Text(_days[d - 1]),
                                selected: x.days.contains(d),
                                onSelected: (v) => _change({
                                      'days': [
                                        ...x.days.where((y) => y != d),
                                        if (v) d
                                      ]..sort()
                                    })),
                        ]),
                        const SizedBox(height: 12),
                        _Count(x.rules),
                        TextButton.icon(
                            onPressed: () => setState(() {
                                  _list.removeAt(_at);
                                  _at = 0;
                                }),
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Delete schedule')),
                      ],
                    ]),
              ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: _loaded ? _save : null, child: const Text('Save')),
      ],
    );
  }
}

String clockText(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
