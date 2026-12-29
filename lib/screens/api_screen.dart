import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../otp.dart';
import '../ui.dart';
import '../widgets.dart';
import 'channel_options.dart';
import 'flipkart_labels.dart';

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
  ], syncs: true),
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

/// The live state of one channel: (label, colour, detail). [sync] is what the
/// script last reported for the account.
(String, Color, String) channelState(
    String? portal, Map<String, dynamic>? sync, DateTime now) {
  if (portal == null) return ('No API added', AppColors.muted, '');
  if (portal != 'Flipkart' && portal != 'Amazon') {
    return ('Sync not built yet', AppColors.muted, 'Keys are saved');
  }
  DateTime? time(String k) => (sync?[k] as Timestamp?)?.toDate();
  String ago(DateTime t) {
    final m = now.difference(t).inMinutes;
    if (m < 1) return 'just now';
    if (m < 60) return '$m min ago';
    if (m < 60 * 24) return '${m ~/ 60} h ago';
    return '${m ~/ (60 * 24)} days ago';
  }

  final at = time('at');
  if (at == null) return ('Not checked yet', AppColors.amber, 'Press Check now');
  final good = time('okAt');
  final last = good == null ? 'Never synced' : 'Last good sync ${ago(good)}';
  if (sync!['ok'] != true) {
    return ('Not working', AppColors.red,
        '${sync['error']}\n$last · checked ${ago(at)}');
  }
  if (now.difference(at).inMinutes > 15) {
    return ('Stopped', AppColors.amber, 'No check since ${ago(at)}');
  }
  return ('Working', AppColors.green, 'Synced ${ago(at)}');
}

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
  Timer? _tick;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _load();
    // Keeps "5 min ago" honest.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final r = await mailService({'action': 'api_check'});
    if (!mounted) return;
    setState(() => _checking = false);
    if (r['ok'] != true) toast(context, '${r['error']}');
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

  Future<void> _rename(String account) async {
    final out = await showRecordForm(context,
        title: 'Change account name',
        fields: const [FieldSpec('name', 'Account name', required: true)],
        initial: {'name': account});
    if (out == null) return;
    await renameAccount(account, '${out['name']}'.trim());
    if (mounted) toast(context, 'Name changed');
  }

  Future<void> _add([String? account]) async {
    final note = await showDialog<String>(
        context: context, builder: (_) => _AddDialog(account: account));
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
            : AccountsBuilder(
                builder: (context, accounts) =>
                    StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: col('syncStatus').snapshots(),
                  builder: (context, snap) => _channels(accounts, {
                    for (final d in snap.data?.docs ?? <Doc>[])
                      s(d.data()['account']): d.data()
                  }),
                ),
              ),
      );

  Widget _channels(
      List<String> accounts, Map<String, Map<String, dynamic>> sync) {
    final connected = {for (final c in _list!) '${c['account']}'};
    final rows = <Map<String, dynamic>>[
      ..._list!,
      for (final a in accounts)
        if (!connected.contains(a)) {'account': a},
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
              onPressed: _checking ? null : _check,
              icon: const Icon(Icons.sync),
              label: Text(_checking ? 'Checking…' : 'Check now')),
        ),
        if (_error != null)
          Padding(
              padding: const EdgeInsets.all(12),
              child:
                  Text(_error!, style: const TextStyle(color: AppColors.red))),
        for (final (i, c) in rows.indexed) Appear(order: i, child: _row(c, sync)),
      ],
    );
  }

  Widget _row(
      Map<String, dynamic> c, Map<String, Map<String, dynamic>> sync) {
    final account = '${c['account']}';
    final portal = c['portal'] as String?;
    final (label, color, detail) =
        channelState(portal, sync[account], DateTime.now());
    final key = '${c['key'] ?? ''}';
    final note = portal == 'Amazon' || portal == 'Flipkart'
        ? s(sync[account]?['stockNote'])
        : '';
    final lines = [detail, note].where((x) => x.isNotEmpty).join('\n');
    final actions = <Widget>[
          Pill(label, color),
          if (portal == null) ...[
            IconButton(
                tooltip: 'Change name',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _rename(account)),
            OutlinedButton(
                onPressed: () => _add(account),
                child: const Text('Add details')),
          ],
          if (portal == 'Flipkart')
            IconButton(
                tooltip: 'Labels',
                icon: const Icon(Icons.receipt_long_outlined),
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => const FlipkartLabelsPage()))),
          if (portal == 'Amazon' || portal == 'Flipkart')
            IconButton(
                tooltip: 'Stock update',
                icon: const Icon(Icons.inventory_2_outlined),
                onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _StockDialog(account, portal!))),
          IconButton(
              tooltip: 'Channel options',
              icon: const Icon(Icons.tune),
              onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => ChannelOptions(account))),
          if (key.isNotEmpty)
            IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.link_off),
                onPressed: () async {
                  if (!await confirm(
                      context, 'Remove $account? Its keys are deleted.')) {
                    return;
                  }
                  final r = await mailService(
                      {'action': 'api_remove', 'key': key});
                  if (mounted && r['ok'] != true) toast(context, '${r['error']}');
                  _load();
                }),
    ];
    // On a phone the buttons go under the name, or the name gets no room.
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final tile = ListTile(
        onTap: portal == null ? () => _add(account) : null,
        leading: CircleAvatar(
            backgroundColor: channelColor(portal ?? account),
            child: Text(channelShort(portal ?? account),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800))),
        title: Text(account),
        subtitle: lines.isEmpty ? null : Text(lines),
        trailing:
            narrow ? null : Row(mainAxisSize: MainAxisSize.min, children: actions),
      );
    return Card(
      child: !narrow
          ? tile
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              tile,
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: actions),
              ),
            ]),
    );
  }
}

/// The switch for sending our stock to one Amazon account.
class _StockDialog extends StatefulWidget {
  const _StockDialog(this.account, this.portal);
  final String account, portal;

  @override
  State<_StockDialog> createState() => _StockDialogState();
}

class _StockDialogState extends State<_StockDialog> {
  late final _doc = col('settings')
      .doc('amazonStock_${widget.account.replaceAll('/', '-')}');
  final _skus = TextEditingController();
  bool _on = false, _all = false, _loaded = false;

  @override
  void initState() {
    super.initState();
    _skus.addListener(() => setState(() {}));
    _doc.get().then((d) {
      if (!mounted) return;
      setState(() {
        _on = d.data()?['on'] == true;
        _skus.text = s(d.data()?['skus']);
        _all = _on && _skus.text.isEmpty;
        _loaded = true;
      });
    });
  }

  @override
  void dispose() {
    _skus.dispose();
    super.dispose();
  }

  /// An empty list means "all" to the script, so a test needs at least one.
  bool get _ready => _loaded && (!_on || _all || _skus.text.trim().isNotEmpty);

  Future<void> _save() async {
    if (_on &&
        _all &&
        !await confirm(context,
            'Change the quantity of every linked SKU on ${widget.account}?')) {
      return;
    }
    await _doc.set({'on': _on, 'skus': _all ? '' : _skus.text.trim()});
    if (!mounted) return;
    toast(context,
        _on ? 'Saved. Stock is sent within 10 minutes.' : 'Stock update is off.');
    Navigator.pop(context);
  }

  Widget _box(Color color, Widget child) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            border: Border.all(color: color.withValues(alpha: 0.3)),
            borderRadius: BorderRadius.circular(12)),
        child: child,
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Row(children: [
          const CircleAvatar(child: Icon(Icons.inventory_2_outlined)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('${widget.portal} stock update',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                Text(widget.account,
                    style: const TextStyle(
                        fontSize: 13, color: AppColors.muted)),
              ])),
          Pill(_on ? 'On' : 'Off', _on ? AppColors.green : AppColors.muted),
        ]),
        content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  _box(
                      AppColors.muted,
                      SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('Send my stock to ${widget.portal}'),
                          subtitle: const Text(
                              'Updates the quantity on your live listings.'),
                          value: _on,
                          onChanged: _loaded
                              ? (v) => setState(() => _on = v)
                              : null)),
                  if (_on) ...[
                    const SizedBox(height: 16),
                    SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                              value: false, label: Text('Test few SKUs')),
                          ButtonSegment(
                              value: true, label: Text('All linked SKUs')),
                        ],
                        selected: {_all},
                        onSelectionChanged: (v) =>
                            setState(() => _all = v.first)),
                    const SizedBox(height: 12),
                    if (_all)
                      _box(
                          AppColors.red,
                          Text(
                              'Every linked SKU with stock added will change on ${widget.portal}. Check your stock first.'))
                    else
                      TextField(
                          controller: _skus,
                          minLines: 3,
                          maxLines: 5,
                          decoration: InputDecoration(
                              labelText: '${widget.portal} SKUs to test',
                              alignLabelWithHint: true,
                              helperText: 'One SKU on each line. Start with 2 or 3.')),
                  ],
                  const SizedBox(height: 12),
                  const Text(
                      'Items without stock and FBA listings are never changed.',
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _ready ? _save : null, child: const Text('Save')),
        ],
      );
}

class _AddDialog extends StatefulWidget {
  const _AddDialog({this.account});

  /// The account whose details are being added, if picked from its row.
  final String? account;

  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  late _Portal _portal = _portals.firstWhere(
      (p) => channelShort(widget.account ?? '') == channelShort(p.name),
      orElse: () => _portals.first);
  late final _account = TextEditingController(text: widget.account);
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
        title: Text(widget.account == null ? 'Add account' : 'Add details'),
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
                      hintText: '${_portal.name} (your shop name)')),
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
