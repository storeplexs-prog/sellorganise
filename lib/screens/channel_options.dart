import 'package:flutter/material.dart';

import '../data.dart';
import '../widgets.dart';
import 'invi_extras.dart';

/// key -> (label, value when never set)
const channelSwitches = {
  'active': ('Active', true),
  'inventorySync': ('Inventory sync', true),
  'orderSync': ('Orders sync', true),
  'processNow': ('Process orders immediately', false),
  'printSku': ('Print master SKU on labels', true),
  'printDate': ('Print date on labels', false),
  'printShelf': ('Print shelf on labels', false),
};

/// The settings of one channel. Saved now; the sync and label ones take
/// effect when that channel's API is connected.
class ChannelOptions extends StatefulWidget {
  const ChannelOptions(this.account, {super.key});
  final String account;

  @override
  State<ChannelOptions> createState() => _ChannelOptionsState();
}

class _ChannelOptionsState extends State<ChannelOptions> {
  late final _doc = col('settings')
      .doc('channel_${widget.account.replaceAll('/', '-')}');
  final _values = <String, bool>{
    for (final e in channelSwitches.entries) e.key: e.value.$2
  };
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _doc.get().then((d) {
      if (!mounted) return;
      setState(() {
        for (final k in channelSwitches.keys) {
          final v = d.data()?[k];
          if (v is bool) _values[k] = v;
        }
        _loaded = true;
      });
    }).catchError((Object e) {
      if (mounted) toast(context, 'Could not load: $e');
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.account),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('These are saved now and are used when this '
                  'channel\'s API is connected. Amazon stock sending has its '
                  'own switch beside this button.'),
              for (final e in channelSwitches.entries)
                SwitchListTile(
                    dense: true,
                    title: Text(e.value.$1),
                    value: _values[e.key]!,
                    onChanged: !_loaded
                        ? null
                        : (v) => setState(() => _values[e.key] = v)),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                    onPressed: () => needsApi(context, 'Sync channel listing'),
                    icon: const Icon(Icons.sync, size: 18),
                    label: const Text('Sync listing')),
                if (widget.account.startsWith('Meesho'))
                  OutlinedButton.icon(
                      onPressed: () =>
                          needsApi(context, 'Resync Meesho products'),
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Resync products')),
              ]),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: !_loaded
                  ? null
                  : () async {
                      await _doc.set(_values);
                      if (context.mounted) Navigator.pop(context);
                    },
              child: const Text('Save')),
        ],
      );
}
