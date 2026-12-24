import 'package:flutter/material.dart';

import '../../data.dart';
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'common.dart';
import '../../bulk.dart';

/// Channel SKUs seen in Orders and the Stock tab that have no link yet.
Future<List<LinkRow>> findUnlinked(ImsData d) async {
  final known = {for (final l in d.links) '${l.account}|${l.sku}'.toLowerCase()};
  final snaps = await Future.wait([
    col('orders').orderBy('date', descending: true).limit(500).get(),
    col('products').get(),
  ]);
  final out = <LinkRow>[];
  for (final snap in snaps) {
    for (final x in snap.docs) {
      final sku = s(x.data()['sku']).trim(), acc = s(x.data()['account']);
      if (sku.isEmpty || !d.accounts.contains(acc)) continue;
      if (known.add('$acc|$sku'.toLowerCase())) out.add(LinkRow(sku, acc, ''));
    }
  }
  return out;
}

/// Link Channel SKUs: marketplace listing SKU -> master SKU or bundle.
class LinksPage extends StatefulWidget {
  const LinksPage(this.d, {super.key, required this.go});
  final ImsData d;
  final ValueChanged<String> go;

  @override
  State<LinksPage> createState() => _LinksPageState();
}

class _LinksPageState extends State<LinksPage> {
  String _tab = 'Linked';
  String _q = '';
  String _acc = '';
  List<LinkRow> _seen = const [];
  final _picked = <String>{};

  static String _key(ChannelLink l) => '${l.account}|${l.sku}';

  Future<bool> _bulkLink(List<ChannelLink> rows) async {
    final v = await pickFrom(context,
        'Master SKU for ${rows.length} channel SKUs', skuOptions(widget.d));
    if (v == null) return false;
    await saveLinks(
        [for (final l in rows) LinkRow(l.sku, l.account, v)], widget.d);
    if (mounted) toast(context, '${rows.length} SKUs → $v');
    return true;
  }

  Future<bool> _bulkDelete(List<ChannelLink> rows) async {
    final saved = rows.where((l) => l.id.isNotEmpty).toList();
    if (saved.isEmpty) {
      toast(context, 'These come from orders. There is nothing to delete');
      return false;
    }
    if (!await confirm(context, 'Remove ${saved.length} channel SKUs?')) {
      return false;
    }
    await writeMany(saved.map((l) => col('listingMap').doc(l.id)), null);
    return true;
  }

  @override
  void initState() {
    super.initState();
    findUnlinked(widget.d).then((v) {
      if (mounted) setState(() => _seen = v);
    }).catchError((Object e) {
      if (mounted) toast(context, 'Could not read order SKUs: $e');
    });
  }

  Future<void> _link(String sku, String account, String master) async {
    try {
      await saveLinks([LinkRow(sku, account, master)], widget.d);
      if (mounted) toast(context, '$sku → $master');
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final linked = d.links.where((l) => l.master.isNotEmpty).toList();
    final known = {
      for (final l in d.links) '${l.account}|${l.sku}'.toLowerCase()
    };
    final un = <ChannelLink>[
      ...d.links.where((l) => l.master.isEmpty),
      for (final r in _seen)
        if (!known.contains('${r.account}|${r.sku}'.toLowerCase()))
          ChannelLink('', r.sku, r.account, ''),
    ];
    final list = (_tab == 'Linked' ? linked : un)
        .where((l) =>
            (_acc.isEmpty || l.account == _acc) &&
            '${l.sku} ${l.master}'.toLowerCase().contains(_q))
        .toList()
      ..sort((a, b) => a.sku.toLowerCase().compareTo(b.sku.toLowerCase()));
    return Column(children: [
      ToolBar(children: [
        TabChips(
            tabs: {'Un-linked': un.length, 'Linked': linked.length},
            value: _tab,
            onChanged: (v) => setState(() => _tab = v)),
        SearchBox(
            hint: 'Channel or master SKU',
            onChanged: (v) => setState(() => _q = v)),
        Drop<String>(
            width: 230,
            label: 'Account',
            value: _acc,
            items: {'': 'All accounts', for (final a in d.accounts) a: a},
            onChanged: (v) => setState(() => _acc = v)),
        FilledButton.icon(
            onPressed: () => showDialog<void>(
                context: context, builder: (_) => _AddLinks(d)),
            icon: const Icon(Icons.add_link, size: 18),
            label: const Text('Link SKUs')),
        OutlinedButton.icon(
            onPressed: () => widget.go('Bulk Link Channel SKUs'),
            icon: const Icon(Icons.upload_file, size: 18),
            label: const Text('Excel')),
      ]),
      BulkBar<ChannelLink>(
        rows: list,
        keyOf: _key,
        picked: _picked,
        onChanged: () => setState(() {}),
        actions: [
          BulkAction('Set master SKU', Icons.link, _bulkLink),
          BulkAction('Delete', Icons.delete_outline, _bulkDelete),
        ],
      ),
      Expanded(
        child: list.isEmpty
            ? EmptyNote(_tab == 'Linked'
                ? 'No linked SKU here.'
                : 'No un-linked SKU here.')
            : ListView.builder(
                padding: const EdgeInsets.only(top: 4, bottom: 40),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final l = list[i];
                  final m = d.all[l.master];
                  final can = m == null ? null : d.sellableOf(m);
                  return Pickable(
                      id: _key(l),
                      picked: _picked,
                      onChanged: () => setState(() {}),
                      child: RowCard(
                    title: l.sku,
                    subtitle: l.master.isNotEmpty && m == null
                        ? 'Master SKU ${l.master} is missing. Choose again'
                        : m?.name,
                    right: [
                      Pill(l.account, channelColor(l.account)),
                      if (l.master.isNotEmpty)
                        Figure(
                            'Available', can == null ? '–' : qtyText(can)),
                      PickField(
                        width: 230,
                        label: 'Master SKU / bundle',
                        value: l.master,
                        options: skuOptions(d),
                        onPicked: (v) => _link(l.sku, l.account, v),
                      ),
                      if (l.id.isNotEmpty)
                        IconButton(
                          tooltip: 'Delete this channel SKU',
                          icon: const Icon(Icons.delete_outline,
                              color: AppColors.muted),
                          onPressed: () async {
                            if (!await confirm(
                                context, 'Remove ${l.sku} from the list?')) {
                              return;
                            }
                            try {
                              await deleteLink(l);
                            } catch (e) {
                              if (context.mounted) {
                                toast(context, 'Not removed: $e');
                              }
                            }
                          },
                        ),
                    ],
                  ));
                },
              ),
      ),
    ]);
  }
}

class _AddLinks extends StatefulWidget {
  const _AddLinks(this.d);
  final ImsData d;

  @override
  State<_AddLinks> createState() => _AddLinksState();
}

class _AddLinksState extends State<_AddLinks> {
  late String _acc =
      widget.d.accounts.isEmpty ? '' : widget.d.accounts.first;
  String _master = '';
  final _skus = TextEditingController();
  List<String> _errors = const [];

  @override
  void dispose() {
    _skus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final skus = {
      for (final x in _skus.text.split('\n'))
        if (x.trim().isNotEmpty) x.trim()
    };
    if (skus.isEmpty || _acc.isEmpty) {
      setState(() => _errors = ['Choose the account and enter channel SKUs']);
      return;
    }
    final moved = widget.d.links
        .where((l) =>
            l.account == _acc &&
            l.master.isNotEmpty &&
            l.master != _master &&
            findCode(l.sku, skus) != null)
        .toList();
    if (moved.isNotEmpty &&
        !await confirm(
            context,
            '${moved.length} SKU already linked to another master SKU '
            '(${moved.take(3).map((l) => l.sku).join(', ')}). Change them?')) {
      return;
    }
    await saveLinks([for (final x in skus) LinkRow(x, _acc, _master)], widget.d);
    if (!mounted) return;
    toast(context, '${skus.length} channel SKUs saved');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    return AlertDialog(
      title: const Text('Link channel SKUs'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 6),
            Drop<String>(
                label: 'Account *',
                value: _acc,
                items: {for (final a in d.accounts) a: a},
                onChanged: (v) => setState(() => _acc = v)),
            const SizedBox(height: 14),
            PickField(
                label: 'Master SKU / bundle',
                value: _master,
                options: skuOptions(d),
                onPicked: (v) => setState(() => _master = v)),
            const SizedBox(height: 14),
            TextField(
              controller: _skus,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(
                  labelText: 'Channel SKUs, one in each line *',
                  alignLabelWithHint: true),
            ),
            ErrorBox(_errors),
          ]),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        BusyButton(label: 'Save', onPressed: _save),
      ],
    );
  }
}
