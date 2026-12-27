import 'package:flutter/material.dart';

import '../data.dart';
import '../sync_listing.dart';
import '../widgets.dart';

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
  bool _syncing = false;
  String _result = '';

  Future<void> _sync() async {
    setState(() {
      _syncing = true;
      _result = '';
    });
    var line = '';
    try {
      line = await syncListings(widget.account);
    } catch (e) {
      line = 'Could not sync: $e';
    }
    if (mounted) {
      setState(() {
        _syncing = false;
        _result = line;
      });
    }
  }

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
              const Text('The switches below are only saved for now; they do '
                  'not change anything yet. Amazon stock sending has its own '
                  'switch beside this button.'),
              for (final e in channelSwitches.entries)
                SwitchListTile(
                    dense: true,
                    title: Text(e.value.$1),
                    value: _values[e.key]!,
                    onChanged: !_loaded
                        ? null
                        : (v) => setState(() => _values[e.key] = v)),
              OutlinedButton.icon(
                  onPressed: _syncing ? null : _sync,
                  icon: const Icon(Icons.sync, size: 18),
                  label: Text(_syncing ? 'Syncing…' : 'Sync listing')),
              // Meesho gives no product API, so its SKUs come from the orders.
              if (widget.account.startsWith('Meesho'))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                      onPressed: _syncing ? null : _sync,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Resync products')),
                ),
              if (_result.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_result)),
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
