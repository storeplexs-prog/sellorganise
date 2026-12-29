import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../ims/logic.dart';
import '../ims/order_logic.dart' show isPacked;
import '../ims/store.dart' show myName, saveChanges;
import '../ims/xlsx.dart';
import '../popup.dart';
import '../ui.dart';
import '../widgets.dart';
import 'order_table.dart' show whenText;
import 'returns_page.dart';
import '../listing_photo.dart';
import 'camera_scan.dart';

/// Where a received return stands: 'Pending' until it is back on its shelf.
String? putawayTab(Map<String, dynamic> o) {
  // A cancelled parcel that was already made up waits here by itself.
  final cancelled = s(o['status']) == 'Cancelled' &&
      (s(o['putawayAsked']).isNotEmpty ||
          s(o['putaway']).isNotEmpty ||
          (isPacked(o) && s(o['stockMove']) == 'out'));
  if (returnTab(o) != 'Received' && !cancelled) return null;
  return s(o['putaway']).isEmpty ? 'Pending' : 'Completed';
}

/// The two kinds of putaway list.
const putawayTypes = {
  'cancelled': 'Cancelled orders',
  'returns': 'Returns (RTO & CIR)',
};

/// Where a put-away piece goes.
const putawayStock = {
  'good': 'Good Inventory',
  'bad': 'Bad Inventory',
  'missing': 'Missing',
};

/// Why an order cannot go on a list of this [type]; null when it can.
String? putawayRefusal(Map<String, dynamic> o, String type) {
  if (s(o['putaway']).isNotEmpty) return 'already put away';
  if (s(o['putawayList']).isNotEmpty) {
    return 'already on ${s(o['putawayList'])}';
  }
  if (type == 'cancelled') {
    return s(o['status']) == 'Cancelled' ? null : 'not a cancelled order';
  }
  return isReturn(o) ? null : 'not a return';
}

/// Whether completing the putaway still has to add this piece to stock.
bool putawayAdds(Map<String, dynamic> o) {
  final done = s(o['stockMove']);
  if (done == 'in' || done == 'damaged') return false; // already back
  // A cancelled order that never left the stock must not be added.
  return s(o['status']) != 'Cancelled' || done == 'out';
}

/// "PUT-n", one higher than the last.
Future<String> _newList(String type) async {
  final seq = col('settings').doc('putawaySeq');
  final no = await db.runTransaction<int>((tx) async {
    final next = n((await tx.get(seq)).data()?['last']).toInt() + 1;
    tx.set(seq, {'last': next});
    return next;
  });
  final id = 'PUT-$no';
  final at = DateTime.now().millisecondsSinceEpoch;
  await col('putaways').doc(id).set({
    'no': no,
    'type': type,
    'status': 'pending',
    'createdAt': at,
    'updatedAt': at,
    'createdBy': myName(),
    'items': <Map<String, dynamic>>[],
  });
  return id;
}

/// Finds the orders with these order or tracking IDs and puts them on the list.
/// Returns (lines added, why the others were not).
Future<(int, List<String>)> addToPutaway(
    String listId, String type, List<String> codes) async {
  final list = col('putaways').doc(listId);
  final items = [
    for (final x in ((await list.get()).data()?['items'] as List?) ?? const [])
      Map<String, dynamic>.from(x as Map)
  ];
  final masters = {
    for (final d in (await col('masterSkus').get()).docs)
      d.id: Msku.fromMap(d.id, d.data())
  };
  final links = <String, String>{
    for (final d in (await col('listingMap').get()).docs)
      if (s(d.data()['master']).isNotEmpty)
        '${s(d.data()['account'])}|${s(d.data()['sku'])}'.toLowerCase():
            s(d.data()['master'])
  };
  var added = 0;
  final why = <String>[];
  for (final code in codes) {
    final found = <String, Doc>{};
    for (final field in ['orderId', 'tracking', 'retTracking']) {
      for (final value in {code, code.toUpperCase()}) {
        if (found.isNotEmpty) break;
        final got =
            await col('orders').where(field, isEqualTo: value).limit(50).get();
        for (final d in got.docs) {
          if (!isGhost(d.data())) found[d.id] = d;
        }
      }
    }
    if (found.isEmpty) {
      why.add('$code: not found');
      continue;
    }
    for (final d in found.values) {
      final o = d.data();
      if (items.any((x) => x['doc'] == d.id)) {
        why.add('$code: already on this list');
        continue;
      }
      final no = putawayRefusal(o, type);
      if (no != null) {
        why.add('$code: $no');
        continue;
      }
      final sku = s(o['sku']).trim();
      final m = masters[s(o['stockCode']).isNotEmpty
          ? s(o['stockCode'])
          : links['${s(o['account'])}|$sku'.toLowerCase()] ??
              findCode(sku, masters.keys)];
      items.add({
        'doc': d.id,
        'orderId': s(o['orderId']),
        'account': s(o['account']),
        'sku': sku,
        'code': m?.code ?? '',
        'qty': n(o['qty']) <= 0 ? 1 : n(o['qty']),
        'awb': s(o['retTracking']).isNotEmpty
            ? s(o['retTracking'])
            : s(o['tracking']),
        'kind': type == 'cancelled' ? 'Cancelled' : s(o['status']),
        'reason': s(o['retReason']),
        'shelf': m?.homeShelf ?? mainShelf,
        'stock': o['damaged'] == true ? 'bad' : 'good',
      });
      // The parcel is in hand now.
      await d.reference.update({
        'putawayList': listId,
        if (type == 'returns' && s(o['received']).isEmpty) ...scanned(o),
        if (type == 'cancelled') 'putawayAsked': today(),
      });
      added++;
    }
  }
  await list.update(
      {'items': items, 'updatedAt': DateTime.now().millisecondsSinceEpoch});
  return (added, why);
}

/// Puts every piece of the list into stock and closes it. Returns the problems
/// that stopped it; empty when done.
Future<List<String>> completePutaway(String listId) async {
  final ref = col('putaways').doc(listId);
  final data = (await ref.get()).data();
  if (data == null || data['status'] != 'pending') {
    return ['This putaway is already completed'];
  }
  final masters = {
    for (final d in (await col('masterSkus').get()).docs)
      d.id: Msku.fromMap(d.id, d.data())
  };
  final entries = <Entry>[];
  final orders =
      <DocumentReference<Map<String, dynamic>>, Map<String, dynamic>>{};
  final problems = <String>[];
  for (final x in (data['items'] as List?) ?? const []) {
    final item = Map<String, dynamic>.from(x as Map);
    final order = col('orders').doc(s(item['doc']));
    final o = (await order.get()).data();
    if (o == null) continue;
    final kind = s(item['stock']);
    final change = <String, dynamic>{'putaway': today(), 'putawayList': ''};
    if (putawayAdds(o)) {
      if (kind == 'missing') {
        change['stockMove'] = 'skip';
      } else {
        final code = s(item['code']);
        final m = masters[code];
        if (m == null) {
          problems.add(
              '${s(item['orderId'])}: SKU "${s(item['sku'])}" is not linked');
          continue;
        }
        final good = kind != 'bad';
        final note = 'Order ${s(item['orderId'])} ($listId)';
        if (!good && m.isBundle && !m.kit) {
          for (final p in m.parts.entries) {
            entries.add(Entry(AdjType.add, p.key, n(item['qty']) * p.value,
                good: false, note: note));
          }
        } else {
          entries.add(Entry(AdjType.add, code, n(item['qty']),
              shelf: m.isBundle && !m.kit ? '' : s(item['shelf']),
              good: good,
              note: note));
        }
        change.addAll({
          'stockMove': good ? 'in' : 'damaged',
          'stockCode': code,
          'damaged': !good,
        });
      }
    }
    orders[order] = change;
  }
  if (problems.isNotEmpty) return problems;
  final plan = planEntries(entries, masters);
  if (plan.errors.isNotEmpty) return plan.errors;
  // Taken first, so two devices cannot both add the stock.
  final mine = await db.runTransaction<bool>((tx) async {
    if ((await tx.get(ref)).data()?['status'] != 'pending') return false;
    tx.update(ref, {'status': 'completing'});
    return true;
  });
  if (!mine) return ['This putaway is already completed'];
  // Orders first: the automatic stock then leaves them alone.
  final list = orders.entries.toList();
  for (var i = 0; i < list.length; i += 400) {
    final b = db.batch();
    for (final e in list.skip(i).take(400)) {
      b.update(e.key, e.value);
    }
    await b.commit();
  }
  if (plan.changes.isNotEmpty) await saveChanges(plan.changes, 'Putaway');
  final at = DateTime.now().millisecondsSinceEpoch;
  await ref.update({
    'status': 'completed',
    'updatedAt': at,
    'completedAt': at,
    'completedBy': myName(),
  });
  return const [];
}

List<List<Object?>> _sheet(Iterable<Map<String, dynamic>> lists) => [
      [
        'Putaway ID', 'Created At', 'Created By', 'List Type', 'Status',
        'Completed By', 'Channel', 'Order ID', 'AWB', 'SKU', 'Master SKU',
        'Quantity', 'Return Type', 'Reason', 'Shelf', 'Inventory Type'
      ],
      for (final l in lists)
        for (final x in (l['items'] as List?) ?? const [])
          [
            'PUT-${n(l['no']).toInt()}',
            whenText(n(l['createdAt'])),
            s(l['createdBy']),
            putawayTypes[s(l['type'])] ?? '',
            s(l['status']),
            s(l['completedBy']),
            s((x as Map)['account']),
            s(x['orderId']),
            s(x['awb']),
            s(x['sku']),
            s(x['code']),
            n(x['qty']),
            s(x['kind']),
            s(x['reason']),
            s(x['shelf']),
            putawayStock[s(x['stock'])] ?? '',
          ],
    ];

/// Putaway lists: make one, scan the parcels into it, complete it.
class PutawayPage extends StatelessWidget {
  const PutawayPage({super.key});

  Future<String?> _askType(BuildContext context, String title) {
    var type = '';
    return showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Select which orders to scan')),
              for (final e in putawayTypes.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                      type == e.key
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: AppColors.primary),
                  title: Text(e.value),
                  onTap: () => set(() => type = e.key),
                ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel')),
            FilledButton(
                onPressed:
                    type.isEmpty ? null : () => Navigator.pop(context, type),
                child: const Text('Create')),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context, String id) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => PutawayScan(id)));

  Future<void> _create(BuildContext context) async {
    final type = await _askType(context, 'Create putaway');
    if (type == null) return;
    final id = await _newList(type);
    if (context.mounted) _open(context, id);
  }

  /// A sheet with order or tracking IDs in its first column.
  Future<void> _upload(BuildContext context) async {
    final type = await _askType(context, 'Mass upload');
    if (type == null || !context.mounted) return;
    final file = await pickSheet(text: true);
    if (file == null || !context.mounted) return;
    try {
      final codes = <String>{
        for (final row in readSheet(file.$2))
          if (row.isNotEmpty && RegExp(r'\d').hasMatch(row.first))
            row.first.trim()
      }.toList();
      if (codes.isEmpty) return toast(context, 'No IDs in the first column');
      toast(context, 'Adding ${codes.length} IDs...');
      final id = await _newList(type);
      final (added, why) = await addToPutaway(id, type, codes);
      if (!context.mounted) return;
      toast(context,
          '$id: $added added${why.isEmpty ? '' : ', ${why.length} not added'}');
      _open(context, id);
    } catch (e) {
      if (context.mounted) toast(context, 'Could not read the file: $e');
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: QueryList(
          query: col('putaways').orderBy('no', descending: true).limit(200),
          builder: (context, docs) {
            List<Doc> at(bool done) => [
                  for (final d in docs)
                    if ((d.data()['status'] == 'completed') == done) d
                ];
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (hasCamera)
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                              onPressed: () {
                                // Goes on with the open list, if there is one.
                                final open = at(false);
                                open.length == 1
                                    ? _open(context, open.first.id)
                                    : _create(context);
                              },
                              icon: const Icon(Icons.photo_camera_outlined),
                              label: const Text('Scan returns with camera')),
                        ),
                      FilledButton.icon(
                          onPressed: () => _create(context),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Create putaway')),
                      OutlinedButton.icon(
                          onPressed: () => _upload(context),
                          icon: const Icon(Icons.upload_file, size: 18),
                          label: const Text('Mass upload')),
                      OutlinedButton.icon(
                          onPressed: () => giveSheet(context, 'putaways.xlsx',
                              _sheet([for (final d in docs) d.data()])),
                          icon: const Icon(Icons.download, size: 18),
                          label: const Text('Download')),
                    ]),
              ),
              TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    Tab(text: 'Pending Putaway (${at(false).length})'),
                    Tab(text: 'Completed Putaway (${at(true).length})'),
                  ]),
              Expanded(
                child: TabBarView(children: [
                  _table(context, at(false), done: false),
                  _table(context, at(true), done: true),
                ]),
              ),
            ]);
          },
        ),
      );

  /// A phone shows each putaway as a card: the table does not fit it.
  Widget _cards(BuildContext context, List<Doc> list, {required bool done}) =>
      ListView(padding: const EdgeInsets.all(12), children: [
        if (list.isEmpty)
          const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('Nothing here.'))),
        for (final d in list)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        '${d.id} · ${putawayTypes[s(d.data()['type'])] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                        '${whenText(n(d.data()['createdAt']))} · '
                        '${s(d.data()['createdBy'])} · '
                        '${(d.data()['items'] as List?)?.length ?? 0} scanned'),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: done
                          ? OutlinedButton.icon(
                              onPressed: () => giveSheet(context,
                                  '${d.id}.xlsx', _sheet([d.data()])),
                              icon: const Icon(Icons.download, size: 18),
                              label: const Text('Download File'))
                          : FilledButton.icon(
                              onPressed: () => _open(context, d.id),
                              icon: const Icon(Icons.qr_code_scanner, size: 18),
                              label: const Text('Scan returns')),
                    ),
                  ]),
            ),
          ),
      ]);

  Widget _table(BuildContext context, List<Doc> list, {required bool done}) {
    if (MediaQuery.sizeOf(context).width < 600) {
      return _cards(context, list, done: done);
    }
    if (list.isEmpty) {
      return EmptyState(done ? 'Nothing put away yet.' : 'No putaway is open.',
          icon: Icons.move_to_inbox_outlined,
          hint: done ? null : 'Press Create putaway to start one.');
    }
    return _Scroll(
      child: DataTable(
        headingRowColor: const WidgetStatePropertyAll(AppColors.mint),
        columns: [
          for (final c in [
            'Putaway ID', 'Created At', 'Last Updated', 'Created By',
            'List Type', 'Scanned', if (done) 'Completed By', 'Actions'
          ])
            DataColumn(label: Text(c))
        ],
        rows: [
          for (final d in list)
            DataRow(cells: [
              DataCell(Text(d.id,
                  style: const TextStyle(fontWeight: FontWeight.w800))),
              DataCell(Text(whenText(n(d.data()['createdAt'])))),
              DataCell(Text(whenText(n(d.data()['updatedAt'])))),
              DataCell(Text(s(d.data()['createdBy']))),
              DataCell(Text(putawayTypes[s(d.data()['type'])] ?? '')),
              DataCell(Text('${(d.data()['items'] as List?)?.length ?? 0}')),
              if (done) DataCell(Text(s(d.data()['completedBy']))),
              DataCell(done
                  ? OutlinedButton.icon(
                      onPressed: () => giveSheet(
                          context, '${d.id}.xlsx', _sheet([d.data()])),
                      icon: const Icon(Icons.download, size: 18),
                      label: const Text('Download File'))
                  : FilledButton.icon(
                      onPressed: () => _open(context, d.id),
                      icon: const Icon(Icons.qr_code_scanner, size: 18),
                      label: const Text('Scan returns'))),
            ]),
        ],
      ),
    );
  }
}

/// A table that scrolls both ways and fills the width.
class _Scroll extends StatelessWidget {
  const _Scroll({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: box.maxWidth - 32),
              child: child,
            ),
          ),
        ),
      );
}

/// One putaway list: scan parcels in, choose shelf and inventory type.
class PutawayScan extends StatefulWidget {
  const PutawayScan(this.id, {super.key});
  final String id;

  @override
  State<PutawayScan> createState() => _PutawayScanState();
}

class _PutawayScanState extends State<PutawayScan> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  final _picked = <String>{};
  Map<String, Msku> _masters = {};
  Set<String> _shelves = {};
  bool _busy = false;

  DocumentReference<Map<String, dynamic>> get _ref =>
      col('putaways').doc(widget.id);

  @override
  void initState() {
    super.initState();
    Future.wait([col('masterSkus').get(), col('shelves').get()]).then((got) {
      if (!mounted) return;
      setState(() {
        _masters = {
          for (final d in got[0].docs) d.id: Msku.fromMap(d.id, d.data())
        };
        _shelves = {
          mainShelf,
          for (final d in got[1].docs)
            s(d.data()['name']).isEmpty ? d.id : s(d.data()['name']),
          for (final m in _masters.values) ...[m.homeShelf, ...m.inv.keys],
        };
      });
    }).catchError((Object e) {
      if (mounted) toast(context, 'Could not load: $e');
    });
  }

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _scan(String type) async {
    final code = _code.text.trim();
    _code.clear();
    if (!hasCamera) _focus.requestFocus();
    if (code.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final (added, why) = await addToPutaway(widget.id, type, [code]);
      if (mounted) {
        showPopup(context, added > 0 ? 'Added: $code' : why.join('. '),
            wrong: added == 0);
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not add: $e');
    }
    if (mounted) setState(() => _busy = false);
    if (!hasCamera) _focus.requestFocus();
  }

  /// Sets [key] on the ticked lines, or on all when none is ticked.
  Future<void> _set(List<Map<String, dynamic>> items, String key, String value,
      [String? only]) async {
    bool chosen(Map x) => only != null
        ? x['doc'] == only
        : _picked.isEmpty || _picked.contains(x['doc']);
    await _ref.update({
      'items': [
        for (final x in items) chosen(x) ? {...x, key: value} : x
      ],
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> _remove(List<Map<String, dynamic>> items, String doc) async {
    await _ref.update({
      'items': [
        for (final x in items)
          if (x['doc'] != doc) x
      ],
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
    _picked.remove(doc);
    await col('orders').doc(doc).update({'putawayList': ''});
  }

  Future<void> _complete(int count) async {
    if (!await confirm(context,
        'Complete ${widget.id}? The stock of $count lines goes live now.')) {
      return;
    }
    setState(() => _busy = true);
    try {
      final problems = await completePutaway(widget.id);
      if (!mounted) return;
      if (problems.isEmpty) {
        toast(context, '${widget.id} completed. Stock is updated.');
        Navigator.pop(context);
        return;
      }
      showPopup(context, problems.take(4).join('. '), wrong: true);
    } catch (e) {
      if (mounted) toast(context, 'Not completed: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _pick(String value, Map<String, String> all, String hint,
          ValueChanged<String> onChanged) =>
      DropdownButton<String>(
        isDense: true,
        hint: Text(hint),
        value: all.containsKey(value) ? value : null,
        items: [
          for (final e in all.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value))
        ],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.id)),
        body: StreamBuilder(
          stream: _ref.snapshots(),
          builder: (context, snap) {
            final data = snap.data?.data();
            if (data == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final type = s(data['type']);
            final open = data['status'] == 'pending';
            final items = [
              for (final x in (data['items'] as List?) ?? const [])
                Map<String, dynamic>.from(x as Map)
            ];
            final shelves = {
              for (final x in {..._shelves, for (final i in items) s(i['shelf'])})
                if (x.isNotEmpty) x: x
            };
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Wrap(
                    spacing: 14,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (open)
                        inlineCamera((v) {
                          _code.text = v;
                          return _scan(type);
                        }),
                      SizedBox(
                        width: 320,
                        child: TextField(
                          controller: _code,
                          focusNode: _focus,
                          autofocus: !hasCamera,
                          enabled: open,
                          decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.qr_code_scanner),
                              hintText: 'Tracking ID / Order ID'),
                          onSubmitted: (_) => _scan(type),
                        ),
                      ),
                      Text('${putawayTypes[type]} · ${items.length} scanned'),
                      FilledButton.icon(
                          onPressed: !open || _busy || items.isEmpty
                              ? null
                              : () => _complete(items.length),
                          icon: const Icon(Icons.check, size: 18),
                          label: Text(_busy ? 'Working…' : 'Complete Putaway')),
                    ]),
              ),
              Expanded(
                child: items.isEmpty
                    ? const EmptyState('Nothing scanned yet.',
                        icon: Icons.qr_code_scanner,
                        hint: 'Scan the label of the parcel.')
                    : _Scroll(
                        child: DataTable(
                          headingRowColor:
                              const WidgetStatePropertyAll(AppColors.mint),
                          dataRowMaxHeight: 76,
                          headingRowHeight: 64,
                          onSelectAll: (v) => setState(() {
                            _picked.clear();
                            if (v == true) {
                              _picked
                                  .addAll([for (final x in items) s(x['doc'])]);
                            }
                          }),
                          columns: [
                            const DataColumn(label: Text('Sr. No')),
                            const DataColumn(label: Text('Channel')),
                            const DataColumn(label: Text('Order Details')),
                            const DataColumn(label: Text('SKU')),
                            const DataColumn(label: Text('Qty')),
                            const DataColumn(label: Text('Return Type')),
                            DataColumn(
                                label: _pick('', shelves, 'Shelf Location',
                                    (v) => _set(items, 'shelf', v))),
                            DataColumn(
                                label: _pick('', putawayStock, 'Inventory Type',
                                    (v) => _set(items, 'stock', v))),
                            const DataColumn(label: Text('Action')),
                          ],
                          rows: [
                            for (final (i, x) in items.indexed)
                              DataRow(
                                selected: _picked.contains(x['doc']),
                                onSelectChanged: (v) => setState(() => v == true
                                    ? _picked.add(s(x['doc']))
                                    : _picked.remove(x['doc'])),
                                cells: [
                                  DataCell(Text('${i + 1}')),
                                  DataCell(Text(s(x['account']))),
                                  DataCell(Text(
                                      '${s(x['orderId'])}\nAWB: ${s(x['awb'])}')),
                                  DataCell(SizedBox(
                                    width: 270,
                                    child: Row(children: [
                                      ListingPhoto(s(x['account']), s(x['sku'])),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(
                                        _masters[s(x['code'])]?.name.isNotEmpty ==
                                                true
                                            ? '${_masters[s(x['code'])]!.name}\n${s(x['sku'])}'
                                            : s(x['sku']),
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis)),
                                    ]),
                                  )),
                                  DataCell(Text(n(x['qty']).toStringAsFixed(0))),
                                  DataCell(SizedBox(
                                    width: 200,
                                    child: Text(
                                        [s(x['kind']), s(x['reason'])]
                                            .where((t) => t.isNotEmpty)
                                            .join('\n'),
                                        maxLines: 4,
                                        overflow: TextOverflow.ellipsis),
                                  )),
                                  DataCell(_pick(s(x['shelf']), shelves, 'Shelf',
                                      (v) => _set(items, 'shelf', v, s(x['doc'])))),
                                  DataCell(_pick(
                                      s(x['stock']),
                                      putawayStock,
                                      'Type',
                                      (v) =>
                                          _set(items, 'stock', v, s(x['doc'])))),
                                  DataCell(IconButton(
                                      tooltip: 'Remove',
                                      icon: const Icon(Icons.delete_outline,
                                          color: AppColors.red),
                                      onPressed: open && !_busy
                                          ? () => _remove(items, s(x['doc']))
                                          : null)),
                                ],
                              ),
                          ],
                        ),
                      ),
              ),
            ]);
          },
        ),
      );
}
