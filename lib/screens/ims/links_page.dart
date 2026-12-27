import 'package:flutter/material.dart';

import '../../team.dart' show seesOrders;
import '../../data.dart';
import '../../ims/files.dart';
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ims/xlsx.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'common.dart';
import '../../bulk.dart';
import '../../listing_photo.dart';

/// Channel SKUs seen in Orders and the Stock tab that have no link yet.
Future<List<LinkRow>> findUnlinked(ImsData d) async {
  final known = {for (final l in d.links) '${l.account}|${l.sku}'.toLowerCase()};
  final snaps = await Future.wait([
    if (seesOrders)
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
  late String _tab = widget.d.links.any((l) => l.master.isEmpty)
      ? 'Un-linked'
      : 'Linked';
  String _q = '';
  String _acc = '';
  String _portal = 'All';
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

  /// One new product, linked to all the ticked channel SKUs.
  Future<bool> _bulkNew(List<ChannelLink> rows) async {
    final code = await showDialog<String>(
        context: context, builder: (_) => _NewMaster(widget.d, rows));
    if (code == null) return false;
    if (mounted) toast(context, '${rows.length} SKUs → $code');
    return true;
  }

  /// Archived channel SKUs stay out of "Un-linked" and are never linked.
  Future<bool> _bulkArchive(List<ChannelLink> rows, bool archive) async {
    await mergeDocs({
      for (final l in rows)
        col('listingMap').doc(l.id.isNotEmpty
            ? l.id
            : Uri.encodeComponent('${l.account}|${l.sku}')): {
          'sku': l.sku,
          'account': l.account,
          'master': l.master,
          'archived': archive,
        },
    });
    if (mounted) {
      toast(context, '${rows.length} SKUs ${archive ? 'archived' : 'restored'}');
    }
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
    final archived =
        d.links.where((l) => l.archived && l.master.isEmpty).toList();
    final un = <ChannelLink>[
      ...d.links.where((l) => l.master.isEmpty && !l.archived),
      for (final r in _seen)
        if (!known.contains('${r.account}|${r.sku}'.toLowerCase()))
          ChannelLink('', r.sku, r.account, ''),
    ];
    final list = (switch (_tab) {
      'Linked' => linked,
      'Archived' => archived,
      _ => un,
    })
        .where((l) =>
            (_acc.isEmpty || l.account == _acc) &&
            (_portal == 'All' ||
                l.account.toLowerCase().contains(_portal.toLowerCase())) &&
            '${l.sku} ${l.master} ${l.title}'
                .toLowerCase()
                .contains(_q.toLowerCase()))
        .toList()
      ..sort((a, b) => a.sku.toLowerCase().compareTo(b.sku.toLowerCase()));
    return Column(children: [
      ToolBar(children: [
        TabChips(
            tabs: {
              'Un-linked': un.length,
              'Linked': linked.length,
              'Archived': archived.length,
            },
            value: _tab,
            onChanged: (v) => setState(() => _tab = v)),
        TabChips(
            tabs: const {
              'All': null, 'Flipkart': null, 'Meesho': null, 'Amazon': null
            },
            value: _portal,
            onChanged: (v) => setState(() => _portal = v)),
        SearchBox(
            hint: 'SKU or product title',
            onChanged: (v) => setState(() => _q = v)),
        Drop<String>(
            width: 230,
            label: 'Account',
            value: _acc,
            items: {'': 'All accounts', for (final a in d.accounts) a: a},
            onChanged: (v) => setState(() => _acc = v)),
        FilledButton.icon(
            onPressed: () async {
              final saved = await showDialog<bool>(
                  context: context, builder: (_) => _UploadListings(d));
              if (saved == true && mounted) setState(() => _tab = 'Un-linked');
            },
            icon: const Icon(Icons.cloud_upload_outlined, size: 18),
            label: const Text('Upload listings')),
        OutlinedButton.icon(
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
          BulkAction('New master SKU', Icons.add_box_outlined, _bulkNew),
          BulkAction('Set master SKU', Icons.link, _bulkLink),
          if (_tab == 'Un-linked')
            BulkAction('Archive', Icons.archive_outlined,
                (r) => _bulkArchive(r, true)),
          if (_tab == 'Archived')
            BulkAction('Restore', Icons.unarchive_outlined,
                (r) => _bulkArchive(r, false)),
          BulkAction('Delete', Icons.delete_outline, _bulkDelete),
        ],
      ),
      Expanded(
        child: list.isEmpty
            ? EmptyNote(_tab == 'Linked'
                ? 'No linked SKU here.'
                : 'No un-linked SKU here. Press "Upload listings" to add '
                    'your channel SKUs.')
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
                    leading: ListingPhoto(l.account, l.sku, size: 48),
                    title: l.sku,
                    subtitle: l.master.isNotEmpty && m == null
                        ? 'Master SKU ${l.master} is missing. Choose again'
                        : m?.name ?? (l.title.isEmpty ? null : l.title),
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

class _NewMaster extends StatefulWidget {
  const _NewMaster(this.d, this.rows);
  final ImsData d;
  final List<ChannelLink> rows;

  @override
  State<_NewMaster> createState() => _NewMasterState();
}

class _NewMasterState extends State<_NewMaster> {
  late final _code = TextEditingController(text: widget.rows.first.sku);
  late final _name = TextEditingController(
      text: widget.rows
          .map((l) => l.title)
          .firstWhere((t) => t.isNotEmpty, orElse: () => ''));
  List<String> _errors = const [];

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final code = _code.text.trim(), name = _name.text.trim();
    if (!validName(code)) {
      setState(() => _errors = ['Enter a master SKU without "/"']);
      return;
    }
    if (findCode(code, widget.d.all.keys) != null) {
      setState(() => _errors = [
            '$code already exists. Use "Set master SKU" to link to it'
          ]);
      return;
    }
    try {
      await saveMasters({
        code: {'code': code, 'name': name, 'parts': <String, int>{}}
      });
      await saveLinks(
          [for (final l in widget.rows) LinkRow(l.sku, l.account, code)],
          widget.d);
    } catch (e) {
      if (mounted) setState(() => _errors = ['Not saved: $e']);
      return;
    }
    if (mounted) Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('New master SKU'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      'One product for ${widget.rows.length} channel '
                      'SKU${widget.rows.length == 1 ? '' : 's'}.',
                      style: mutedSmall),
                  const SizedBox(height: 12),
                  TextField(
                      controller: _code,
                      decoration:
                          const InputDecoration(labelText: 'Master SKU *')),
                  const SizedBox(height: 14),
                  TextField(
                      controller: _name,
                      decoration:
                          const InputDecoration(labelText: 'Product name')),
                  ErrorBox(_errors),
                ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          BusyButton(label: 'Create and link', onPressed: _save),
        ],
      );
}

class _UploadListings extends StatefulWidget {
  const _UploadListings(this.d);
  final ImsData d;

  @override
  State<_UploadListings> createState() => _UploadListingsState();
}

class _UploadListingsState extends State<_UploadListings> {
  String _acc = '';
  String _file = '';
  Map<String, String> _found = const {};
  List<String> _errors = const [];

  /// SKUs of the file that this account does not have yet.
  Map<String, String> get _fresh {
    final have = {
      for (final l in widget.d.links)
        if (l.account == _acc) l.sku.toLowerCase()
    };
    return {
      for (final e in _found.entries)
        if (!have.contains(e.key.toLowerCase())) e.key: e.value
    };
  }

  Future<void> _pick() async {
    final f = await pickSheet(text: true);
    if (f == null || !mounted) return;
    Map<String, String>? found;
    var error = 'No "SKU" column found in this file';
    try {
      found = readListingFile(readSheets(f.$2));
    } catch (e) {
      error = 'Could not read this file. '
          '${e is FormatException ? e.message : 'Use .xlsx, .xls, .csv or .txt'}';
    }
    if (!mounted) return;
    setState(() {
      _file = f.$1;
      _found = found ?? const {};
      _errors = _found.isEmpty ? [error] : const [];
    });
  }

  Future<void> _save() async {
    final skus = _fresh;
    try {
      await saveListings(_acc, skus);
    } catch (e) {
      if (mounted) setState(() => _errors = ['Not saved: $e']);
      return;
    }
    if (!mounted) return;
    toast(context, '${skus.length} channel SKUs added to $_acc');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final fresh = _fresh;
    final ready = _acc.isNotEmpty && fresh.isNotEmpty;
    return AlertDialog(
      title: const Text('Upload listings'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    'Download the listing file from the seller panel and '
                    'choose it here. For Meesho use the inventory '
                    'update file.',
                    style: mutedSmall),
                const SizedBox(height: 14),
                Drop<String>(
                    label: 'Account *',
                    value: _acc,
                    items: {for (final a in widget.d.accounts) a: a},
                    onChanged: (v) => setState(() => _acc = v)),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                    onPressed: _pick,
                    icon: const Icon(Icons.upload_file, size: 18),
                    label: Text(_file.isEmpty ? 'Choose file' : _file)),
                if (_found.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                      '${_found.length} SKUs in the file · ${fresh.length} new',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  for (final e in fresh.entries.take(5))
                    Text(
                        e.value.isEmpty ? e.key : '${e.key} · ${e.value}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: mutedSmall),
                ],
                ErrorBox(_errors),
              ]),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        BusyButton(
            label: ready ? 'Add ${fresh.length} SKUs' : 'Add SKUs',
            onPressed: ready ? _save : null),
      ],
    );
  }
}
