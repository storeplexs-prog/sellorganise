import 'package:flutter/material.dart';

import '../otp.dart';
import '../ui.dart';
import '../widgets.dart';

class _Portal {
  const _Portal(this.name, this.hint, this.fields, {this.syncs = false});
  final String name, hint;

  /// (key, label, hidden while typing)
  final List<(String, String, bool)> fields;
  final bool syncs;
}

const _portals = [
  _Portal('Flipkart', 'Seller Hub, Manage Profile, Developer Access', [
    ('appId', 'Application ID', false),
    ('appSecret', 'Application Secret', true),
  ], syncs: true),
  _Portal('Amazon', 'Seller Central, Develop apps', [
    ('sellerId', 'Seller ID', false),
    ('clientId', 'LWA Client ID', false),
    ('clientSecret', 'LWA Client Secret', true),
    ('refreshToken', 'Refresh token', true),
  ]),
  _Portal('Meesho', 'API access is given by Meesho on request', [
    ('supplierId', 'Supplier ID', false),
    ('apiToken', 'API token', true),
  ]),
  _Portal('Shopify', 'Shopify admin, Settings, Apps, Develop apps', [
    ('storeDomain', 'Store domain (name.myshopify.com)', false),
    ('accessToken', 'Admin API access token', true),
  ]),
  _Portal('Etsy', 'Etsy developer account', [
    ('shopName', 'Shop name', false),
    ('apiKey', 'API key', true),
    ('refreshToken', 'Refresh token', true),
  ]),
];

/// Seller accounts connected by API. Keys go straight to the private script;
/// they are never stored in the app or its database.
class ApiScreen extends StatefulWidget {
  const ApiScreen({super.key, this.embedded = false});

  /// Shown inside the main window, which already has a title.
  final bool embedded;

  @override
  State<ApiScreen> createState() => _ApiScreenState();
}

class _ApiScreenState extends State<ApiScreen> {
  List<Map<String, dynamic>>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _list = null;
      _error = null;
    });
    final r = await mailService({'action': 'api_list'});
    if (!mounted) return;
    setState(() {
      if (r['ok'] == true) {
        _list = [for (final x in r['list'] as List) Map<String, dynamic>.from(x as Map)];
      } else {
        _error = '${r['error']}';
        _list = const [];
      }
    });
  }

  Future<void> _add() async {
    final note = await showDialog<String>(
        context: context, builder: (_) => const _AddDialog());
    if (note == null || !mounted) return;
    toast(context, note);
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: widget.embedded
            ? null
            : AppBar(title: const Text('API connections')),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: _add,
            icon: const Icon(Icons.add_link),
            label: const Text('Add account')),
        body: _list == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  if (_error != null)
                    Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_error!,
                            style: const TextStyle(color: AppColors.red))),
                  if (_list!.isEmpty && _error == null)
                    const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: Text('No account connected yet.'))),
                  for (final (i, c) in _list!.indexed)
                    Appear(
                      order: i,
                      child: Card(
                        child: ListTile(
                          leading: CircleAvatar(
                              backgroundColor: channelColor('${c['portal']}'),
                              child: Text(channelShort('${c['portal']}'),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800))),
                          title: Text('${c['account']}'),
                          subtitle: Text(c['portal'] == 'Flipkart'
                              ? 'Order sync on'
                              : 'Saved, sync not built yet'),
                          trailing: '${c['key']}'.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Remove',
                                  icon: const Icon(Icons.link_off),
                                  onPressed: () async {
                                    if (!await confirm(context,
                                        'Remove ${c['account']}? Its keys are deleted.')) {
                                      return;
                                    }
                                    final r = await mailService(
                                        {'action': 'api_remove', 'key': c['key']});
                                    if (context.mounted && r['ok'] != true) {
                                      toast(context, '${r['error']}');
                                    }
                                    _load();
                                  }),
                        ),
                      ),
                    ),
                ],
              ),
      );
}

class _AddDialog extends StatefulWidget {
  const _AddDialog();

  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  _Portal _portal = _portals.first;
  final _account = TextEditingController();
  final _values = <String, TextEditingController>{};
  bool _busy = false;
  String? _error;

  TextEditingController _c(String k) =>
      _values.putIfAbsent('${_portal.name}.$k', TextEditingController.new);

  @override
  void dispose() {
    _account.dispose();
    for (final c in _values.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await mailService({
      'action': 'api_save',
      'portal': _portal.name,
      'account': _account.text.trim(),
      'fields': {for (final f in _portal.fields) f.$1: _c(f.$1).text.trim()},
    });
    if (!mounted) return;
    if (r['ok'] == true) {
      Navigator.pop(context, '${r['note']}');
    } else {
      setState(() {
        _busy = false;
        _error = '${r['error']}';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Add account'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final p in _portals)
                  ChoiceChip(
                      label: Text(p.name),
                      selected: _portal == p,
                      onSelected: (_) => setState(() => _portal = p)),
              ]),
              const SizedBox(height: 10),
              Text(
                  '${_portal.hint}.${_portal.syncs ? '' : ' Keys are saved; order sync is not built yet.'}',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              const SizedBox(height: 14),
              TextField(
                  controller: _account,
                  decoration: InputDecoration(
                      labelText: 'Account name',
                      hintText: '${_portal.name} (STOREPLEXS)')),
              for (final f in _portal.fields)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextField(
                      key: ValueKey('${_portal.name}.${f.$1}'),
                      controller: _c(f.$1),
                      obscureText: f.$3,
                      decoration: InputDecoration(labelText: f.$2)),
                ),
              if (_error != null)
                Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(_error!,
                        style: const TextStyle(color: AppColors.red))),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving…' : 'Connect')),
        ],
      );
}
