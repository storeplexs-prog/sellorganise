import 'package:flutter/material.dart';

import '../../data.dart';
import '../../ui.dart';
import '../../widgets.dart';

/// Little stock goes only to the chosen accounts.
class PriorityCard extends StatefulWidget {
  const PriorityCard({super.key, required this.accounts});
  final List<String> accounts;

  @override
  State<PriorityCard> createState() => _PriorityCardState();
}

class _PriorityCardState extends State<PriorityCard> {
  bool _on = false;
  int _below = 2;
  List<String> _first = [];

  @override
  void initState() {
    super.initState();
    col('settings').doc('priority').get().then((d) {
      final m = d.data();
      if (m == null || !mounted) return;
      setState(() {
        _on = m['on'] == true;
        _below = n(m['below']).toInt();
        _first = [for (final a in (m['accounts'] as List?) ?? const []) '$a'];
      });
    }).catchError((Object e) {
      if (mounted) toast(context, 'Could not load: $e');
    });
  }

  Future<void> _save() async {
    setState(() {});
    try {
      await col('settings')
          .doc('priority')
          .set({'on': _on, 'below': _below, 'accounts': _first});
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    }
  }

  @override
  Widget build(BuildContext context) => AppCard(
        title: 'Stock priority',
        subtitle: 'When a product is almost finished, only the accounts you '
            'choose get its stock. The others are sent 0.',
        trailing: Switch(
            value: _on,
            onChanged: (v) {
              _on = v;
              _save();
            }),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('When stock is $_below or less'),
            IconButton(
                tooltip: 'Less',
                onPressed: _below <= 1
                    ? null
                    : () {
                        _below--;
                        _save();
                      },
                icon: const Icon(Icons.remove_circle_outline)),
            IconButton(
                tooltip: 'More',
                onPressed: () {
                  _below++;
                  _save();
                },
                icon: const Icon(Icons.add_circle_outline)),
          ]),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in widget.accounts)
              FilterChip(
                  label: Text(a),
                  selected: _first.contains(a),
                  onSelected: (v) {
                    _first = [..._first.where((x) => x != a), if (v) a];
                    _save();
                  }),
          ]),
          if (_on && _first.isEmpty)
            const Text('Choose at least one account, or nothing changes.'),
        ]),
      );
}
