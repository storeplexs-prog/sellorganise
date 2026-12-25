import 'package:flutter/material.dart';

import '../data.dart';
import '../processor.dart';
import '../ui.dart';
import '../widgets.dart';
import 'run_history_card.dart';
import 'schedules_card.dart';

/// Switch the auto processor on and choose how far it takes new orders.
class ProcessorPage extends StatefulWidget {
  const ProcessorPage({super.key});

  @override
  State<ProcessorPage> createState() => _ProcessorPageState();
}

class _ProcessorPageState extends State<ProcessorPage> {
  AutoRules? _rules;
  AutoResult? _last;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    col('settings').doc('processor').get().then((d) {
      if (mounted) setState(() => _rules = AutoRules.from(d.data()));
    }).catchError((Object e) {
      if (mounted) toast(context, 'Could not load: $e');
    });
  }

  Future<void> _save(AutoRules r) async {
    setState(() => _rules = r);
    await col('settings').doc('processor').set(r.toMap());
  }

  Future<void> _runNow() async {
    setState(() => _busy = true);
    try {
      final r = await runProcessor(_rules!);
      if (mounted) setState(() => _last = r);
    } catch (e) {
      if (mounted) toast(context, 'Could not run: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = _rules;
    if (r == null) return const Center(child: CircularProgressIndicator());
    AutoRules copy(
            {bool? on, bool? pick, bool? pack, List<String>? accounts}) =>
        AutoRules(
            on: on ?? r.on,
            pick: pick ?? r.pick,
            pack: pack ?? r.pack,
            accounts: accounts ?? r.accounts);

    return ListView(padding: const EdgeInsets.all(20), children: [
      AppCard(
        title: 'Auto processor',
        subtitle: r.on ? 'Running while the app is open' : 'Switched off',
        trailing: Switch(value: r.on, onChanged: (v) => _save(copy(on: v))),
        child: Column(children: [
          const ListTile(
              leading: Icon(Icons.playlist_add_check),
              title: Text('Put new orders on a picklist'),
              subtitle: Text('Only orders with a linked SKU and enough stock')),
          SwitchListTile(
              value: r.pick || r.pack,
              onChanged: r.pack ? null : (v) => _save(copy(pick: v)),
              title: const Text('Also mark them picked')),
          SwitchListTile(
              value: r.pack,
              onChanged: (v) => _save(copy(pack: v)),
              title: const Text('Also mark them packed'),
              subtitle: const Text('Takes the stock out')),
        ]),
      ),
      const SizedBox(height: 12),
      AccountsBuilder(
        builder: (context, accounts) => AppCard(
          title: 'Accounts',
          subtitle: r.accounts.isEmpty ? 'All accounts' : 'Only these',
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in accounts)
              FilterChip(
                  label: Text(a),
                  selected: r.accounts.contains(a),
                  onSelected: (v) => _save(copy(accounts: [
                        ...r.accounts.where((x) => x != a),
                        if (v) a
                      ]))),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      const SchedulesCard(),
      const SizedBox(height: 12),
      const RunHistoryCard(),
      const SizedBox(height: 12),
      AppCard(
        title: 'Run',
        subtitle: 'This does not confirm anything on the marketplace.',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FilledButton.icon(
              onPressed: _busy ? null : _runNow,
              icon: const Icon(Icons.play_arrow),
              label: Text(_busy ? 'Working…' : 'Run now')),
          if (_last != null) ...[
            const SizedBox(height: 12),
            Text('Processed ${_last!.changes.length}, '
                'held ${_last!.held.length}'),
            for (final reason in _last!.held.values.toSet())
              Text(
                  '$reason: ${_last!.held.values.where((x) => x == reason).length}',
                  style: const TextStyle(color: AppColors.amber)),
          ],
        ]),
      ),
    ]);
  }
}
