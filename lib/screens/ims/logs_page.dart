import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data.dart';
import '../../ims/ledger.dart';
import '../../ims/files.dart';
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'common.dart';

final _when = DateFormat('d MMM yyyy, h:mm a');
String whenText(dynamic t) =>
    t is Timestamp ? _when.format(t.toDate()) : 'Just now';

List<Object?> logCells(Map<String, dynamic> m) => [
      whenText(m['at']), s(m['code']), s(m['type']), s(m['shelf']),
      m['good'] == false ? 'Unsellable' : 'Good',
      n(m['qty']), n(m['stock']), s(m['note']), s(m['source']),
      // Order stock moves by itself, and old records may say "Owner".
      s(m['source']) == 'Order'
          ? 'System'
          : (s(m['by']) == 'Owner' ? 'Company admin' : s(m['by'])),
    ];
const logHeader = <Object?>[
  'Date', 'Master SKU', 'Type', 'Shelf', 'Inventory Type', 'Qty',
  'Stock After', 'Comment', 'Source', 'Updated By'
];

/// Order number -> account, for lines saved before the account was kept.
final _accountOf = <String, String>{};

const _ledgerHeader = <Object?>[
  'SKU', 'Bin', 'Qty', 'Stock', 'Sellable', 'Narration', 'Channel',
  'Category', 'Updated By', 'Date'
];

String _channel(LedgerRow r) {
  final account = r.account.isNotEmpty ? r.account : _accountOf[r.orderId] ?? '';
  final portal = portalOfOrder(r.orderId);
  // Account names usually start with the marketplace already.
  if (account.toLowerCase().startsWith(portal.toLowerCase())) {
    return account.isEmpty ? portal : account;
  }
  return [portal, account].where((x) => x.isNotEmpty).join(' · ');
}

String _date(LedgerRow r) => r.at == null ? 'Just now' : _when.format(r.at!);

List<Object?> _cells(LedgerRow r) => [
      r.sku, r.bin, r.qty, r.stock, r.sellable ? 'YES' : 'NO', r.narration,
      _channel(r), r.category, r.by, _date(r),
    ];

/// Inventory Adjustment Logs: every stock change and every block, with the
/// order, channel and person behind it.
class LogsPage extends StatefulWidget {
  const LogsPage(this.d, {super.key, this.go});
  final ImsData d;
  final ValueChanged<String>? go;

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  String _q = '';
  String _channelPick = '';
  String _category = '';
  String _by = '';
  DateTimeRange? _days;
  int _limit = 200;
  final _picked = <String>{};
  final _asked = <String>{};

  /// Finds the account of older order lines, 30 orders a read.
  Future<void> _findAccounts(List<LedgerRow> rows) async {
    final ids = [
      for (final r in rows)
        if (r.account.isEmpty && r.orderId.isNotEmpty && _asked.add(r.orderId))
          if (!_accountOf.containsKey(r.orderId)) r.orderId
    ];
    if (ids.isEmpty) return;
    try {
      for (var i = 0; i < ids.length; i += 30) {
        final got = await col('orders')
            .where('orderId', whereIn: ids.skip(i).take(30).toList())
            .get();
        for (final x in got.docs) {
          _accountOf[s(x.data()['orderId'])] = s(x.data()['account']);
        }
      }
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('log accounts: $e');
    }
  }

  Map<String, String> _choices(String all, Iterable<String> values) => {
        '': all,
        for (final v in values.toSet().toList()..sort())
          if (v.isNotEmpty) v: v
      };

  @override
  Widget build(BuildContext context) => QueryList(
        key: ValueKey(_limit),
        query: col('stockMoves').orderBy('at', descending: true).limit(_limit),
        builder: (context, docs) {
          final d = widget.d;
          final jobs = blockedFor(
              d.jobs.where((j) => j.open).map((j) => (j.code, j.qty)), d.all);
          final rows = [
            ...blockedRows(d.blocks, d.all, jobs),
            for (final x in docs)
              movedRow(x.id, x.data(), (x.data()['at'] as Timestamp?)?.toDate()),
          ]..sort((a, b) => (b.at ?? DateTime.now())
              .compareTo(a.at ?? DateTime.now()));
          _findAccounts(rows);
          final shown = rows.where((r) {
            if (_channelPick.isNotEmpty && _channel(r) != _channelPick) {
              return false;
            }
            if (_category.isNotEmpty && r.category != _category) return false;
            if (_by.isNotEmpty && r.by != _by) return false;
            final days = _days;
            if (days != null) {
              final at = r.at ?? DateTime.now();
              if (at.isBefore(days.start) ||
                  !at.isBefore(days.end.add(const Duration(days: 1)))) {
                return false;
              }
            }
            return _q.isEmpty ||
                '${r.sku} ${r.narration} ${r.bin}'.toLowerCase().contains(_q);
          }).toList();
          final picked =
              shown.where((r) => _picked.contains(r.id)).toList();
          final out = picked.isEmpty ? shown : picked;
          return Column(children: [
            ToolBar(children: [
              SearchBox(
                  hint: 'SKU, order ID, bin',
                  onChanged: (v) => setState(() => _q = v)),
              Drop<String>(
                width: 200,
                label: 'Channel',
                value: _channelPick,
                items: _choices('All channels', rows.map(_channel)),
                onChanged: (v) => setState(() => _channelPick = v),
              ),
              Drop<String>(
                width: 170,
                label: 'Category',
                value: _category,
                items: _choices('All categories', rows.map((r) => r.category)),
                onChanged: (v) => setState(() => _category = v),
              ),
              Drop<String>(
                width: 170,
                label: 'Updated by',
                value: _by,
                items: _choices('Everyone', rows.map((r) => r.by)),
                onChanged: (v) => setState(() => _by = v),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.date_range, size: 18),
                label: Text(_days == null
                    ? 'Date'
                    : '${DateFormat('d MMM').format(_days!.start)} - '
                        '${DateFormat('d MMM').format(_days!.end)}'),
                onPressed: () async {
                  final got = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2025),
                      lastDate: DateTime.now(),
                      initialDateRange: _days);
                  if (got != null) setState(() => _days = got);
                },
              ),
              if (_days != null)
                IconButton(
                    tooltip: 'All dates',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _days = null)),
              BusyButton(
                outlined: true,
                icon: Icons.download,
                label: picked.isEmpty ? 'Excel' : 'Excel (${picked.length})',
                onPressed: out.isEmpty
                    ? null
                    : () => giveSheet(context, 'stock-log-${today()}.xlsx',
                        [_ledgerHeader, for (final r in out) _cells(r)]),
              ),
              if (widget.go != null)
                FilledButton.icon(
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('New entry'),
                    onPressed: () => widget.go!('Update Inventory')),
            ]),
            Expanded(
              child: shown.isEmpty
                  ? const EmptyNote('No stock changes to show.')
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                      child: Column(children: [
                        if (MediaQuery.sizeOf(context).width < 700)
                          for (final r in shown) _card(r)
                        else
                          Card(
                          margin: EdgeInsets.zero,
                          clipBehavior: Clip.antiAlias,
                          child: LayoutBuilder(
                            builder: (_, box) => SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: ConstrainedBox(
                                constraints:
                                    BoxConstraints(minWidth: box.maxWidth),
                                child: _table(shown),
                              ),
                            ),
                          ),
                        ),
                        if (docs.length >= _limit)
                          TextButton(
                              onPressed: () => setState(() => _limit += 300),
                              child: const Text('Load older')),
                      ]),
                    ),
            ),
          ]);
        },
      );

  /// One stock change on a phone. A tap picks it for the Excel file.
  Widget _card(LedgerRow r) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        color: _picked.contains(r.id) ? AppColors.mint : null,
        child: InkWell(
          onTap: () => setState(() =>
              _picked.contains(r.id) ? _picked.remove(r.id) : _picked.add(r.id)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    child: Text(r.sku,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800))),
                Text('${r.qty > 0 ? '+' : ''}${qtyText(r.qty)}',
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: r.qty < 0 ? AppColors.red : AppColors.green)),
              ]),
              const SizedBox(height: 4),
              Text(r.narration, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 6),
              Text(
                  [
                    r.category,
                    'Stock ${qtyText(r.stock)}',
                    if (r.bin.isNotEmpty) 'Bin ${r.bin}',
                    if (!r.sellable) 'Unsellable',
                  ].join(' · '),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600)),
              Text(
                  [_channel(r), r.by, _date(r)]
                      .where((x) => x.isNotEmpty)
                      .join(' · '),
                  style:
                      const TextStyle(fontSize: 11.5, color: AppColors.muted)),
            ]),
          ),
        ),
      );

  Widget _table(List<LedgerRow> list) => DataTable(
        columnSpacing: 22,
        headingRowColor: const WidgetStatePropertyAll(AppColors.mint),
        columns: [
          for (final c in _ledgerHeader) DataColumn(label: Text('$c'))
        ],
        rows: [
          for (final r in list)
            DataRow(
              selected: _picked.contains(r.id),
              onSelectChanged: (on) => setState(
                  () => on == true ? _picked.add(r.id) : _picked.remove(r.id)),
              cells: [
                DataCell(Text(r.sku,
                    style: const TextStyle(fontWeight: FontWeight.w700))),
                DataCell(Text(r.bin)),
                DataCell(Text('${r.qty > 0 ? '+' : ''}${qtyText(r.qty)}',
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: r.qty < 0 ? AppColors.red : AppColors.green))),
                DataCell(Text(qtyText(r.stock))),
                DataCell(Pill(r.sellable ? 'YES' : 'NO',
                    r.sellable ? AppColors.green : AppColors.amber)),
                DataCell(Text(r.narration)),
                DataCell(Text(_channel(r))),
                DataCell(Pill(
                    r.category,
                    r.category == 'Blocked'
                        ? AppColors.amber
                        : AppColors.blue)),
                DataCell(Text(r.by)),
                DataCell(Text(_date(r))),
              ],
            ),
        ],
      );
}
