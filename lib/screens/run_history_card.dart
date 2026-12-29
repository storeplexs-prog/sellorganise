import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../label_docs.dart';
import '../ui.dart';
import 'order_table.dart';

/// The runs of the auto processor, by day and channel, with downloads.
class RunHistoryCard extends StatefulWidget {
  const RunHistoryCard({super.key, required this.onReattempt});

  /// Opens "Auto Process Now" again, for the orders that failed.
  final VoidCallback onReattempt;

  @override
  State<RunHistoryCard> createState() => _RunHistoryCardState();
}

class _RunHistoryCardState extends State<RunHistoryCard> {
  /// Days back from today; -1 is every kept run.
  int _back = 0;
  String _channel = '';

  /// Ticked cells and channels: key -> the order IDs behind it.
  final _picked = <String, List<String>>{};
  final _side = ScrollController();

  @override
  void dispose() {
    _side.dispose();
    super.dispose();
  }

  Future<void> _get(String name, List<String> ids, String what) async {
    if (what == 'sheet') {
      await giveSheet(context, '$name.xlsx', [
        ['Order ID'],
        for (final o in ids) [o],
      ]);
      return;
    }
    final orders = <Map<String, dynamic>>[];
    for (var i = 0; i < ids.length; i += 30) {
      final got = await col('orders')
          .where('orderId', whereIn: ids.skip(i).take(30).toList())
          .get();
      orders.addAll([for (final d in got.docs) d.data()]);
    }
    if (!mounted) return;
    if (what == 'zip') {
      await downloadOrderZip(context, orders);
    } else {
      await downloadOrderDocs(
          context,
          orders,
          switch (what) {
            'label' => DocKind.label,
            'invoice' => DocKind.invoice,
            _ => DocKind.both,
          });
    }
  }

  // ID, date, channel, orders, then three pairs (single, multi), then sheet.
  static const _w = <double>[
    96, 112, 190, 100, 150, 150, 150, 150, 150, 150, 92 //
  ];
  static const _groups = [
    ('both', 'Combined File', 'Combined', AppColors.primary),
    ('label', 'Labels', 'Labels', AppColors.amber),
    ('invoice', 'Invoices', 'Invoices', AppColors.blue),
  ];
  static const _line = BorderSide(color: AppColors.border);

  static Widget _cell(double width, Widget child,
          {Color? color, double pad = 8}) =>
      Container(
          width: width,
          alignment: Alignment.center,
          padding: EdgeInsets.all(pad),
          decoration: BoxDecoration(
              color: color,
              border: const Border(right: _line, bottom: _line)),
          child: child);

  Widget _tick(String key, List<String> ids) => SizedBox(
        width: 30,
        height: 30,
        child: Checkbox(
          visualDensity: VisualDensity.compact,
          value: _picked.containsKey(key),
          onChanged: ids.isEmpty
              ? null
              : (v) => setState(() =>
                  v == true ? _picked[key] = ids : _picked.remove(key)),
        ),
      );

  Widget _head() {
    Widget head(double width, String text) => _cell(
        width,
        Text(text,
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w700)),
        color: AppColors.side);
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        head(_w[0], 'ID'),
        head(_w[1], 'Date & Time'),
        head(_w[2], 'Channel'),
        head(_w[3], 'Orders'),
        for (var g = 0; g < 3; g++)
          head(_w[4 + g * 2] + _w[5 + g * 2], _groups[g].$2),
        head(_w[10], 'Orders Sheet'),
      ]),
    );
  }

  Widget _subHead() => IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < _w.length; i++)
            _cell(
                _w[i],
                Text(
                    i == 3
                        ? 'Single | Multi'
                        : i >= 4 && i < 10
                            ? '${_groups[(i - 4) ~/ 2].$3} - '
                                '${i.isEven ? 'Single' : 'Multi'} Qty'
                            : '',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12)),
                color: AppColors.mint),
        ]),
      );

  Widget _selectAll(Map<int, Map<String, List<String>>> columns) {
    Widget box(int column) {
      final cells = columns[column] ?? const <String, List<String>>{};
      final on =
          cells.isNotEmpty && cells.keys.every(_picked.containsKey);
      return Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 30,
          height: 30,
          child: Checkbox(
            visualDensity: VisualDensity.compact,
            value: on,
            onChanged: cells.isEmpty
                ? null
                : (_) => setState(() => on
                    ? cells.keys.forEach(_picked.remove)
                    : _picked.addAll(cells)),
          ),
        ),
        const Text('Select all', style: TextStyle(fontSize: 11)),
      ]);
    }

    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < _w.length; i++)
          _cell(_w[i], i == 2 || (i >= 4 && i < 10) ? box(i) : const SizedBox(),
              color: AppColors.bg, pad: 2),
      ]),
    );
  }

  /// One run: its ID and time beside one row for each of its channels.
  Widget _run(Map run, List<_ChannelRun> channels) {
    final at = DateTime.fromMillisecondsSinceEpoch(n(run['at']).toInt());
    final failed = ((run['fails'] as List?) ?? const []).isNotEmpty;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _cell(
            _w[0],
            Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('${run['id']}'.replaceFirst('AUTO-', 'AP-'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12)),
              if ((run['orders'] as List).isNotEmpty)
                IconButton(
                    tooltip: 'Download ZIP',
                    icon: const Icon(Icons.folder_zip, color: AppColors.amber),
                    onPressed: () => _get('${run['id']}',
                        [for (final o in run['orders'] as List) '$o'], 'zip')),
            ])),
        _cell(
            _w[1],
            Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(whenText(at.millisecondsSinceEpoch),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12)),
              if (failed)
                TextButton(
                    onPressed: widget.onReattempt,
                    child: const Text('Failures\nReattempt Job',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, color: AppColors.red))),
            ])),
        Column(mainAxisSize: MainAxisSize.min, children: [
          for (final c in channels) _channelRow('${run['id']}', c),
        ]),
      ]),
    );
  }

  Widget _channelRow(String id, _ChannelRun c) {
    Widget docs(int g, bool multi) {
      final kind = _groups[g].$1;
      final ids = multi ? c.multi : c.single;
      if (ids.isEmpty) {
        return Text('No ${multi ? 'Multi' : 'Single'} Orders',
            style: const TextStyle(fontSize: 12, color: AppColors.muted));
      }
      return Row(mainAxisSize: MainAxisSize.min, children: [
        _tick('$id|${c.account}|$kind|$multi', ids),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: _groups[g].$4,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6))),
          onPressed: () => _get('$id-${c.account}', ids, kind),
          child: Text('${ids.length} Orders'),
        ),
      ]);
    }

    final all = [...c.single, ...c.multi];
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _cell(
            _w[2],
            Row(children: [
              _tick('$id|${c.account}|channel', all),
              const SizedBox(width: 4),
              Expanded(
                  child: Text(c.account,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700))),
            ])),
        _cell(
            _w[3],
            Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${all.length + c.fails.length}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${c.single.length} | ${c.multi.length}',
                  style: const TextStyle(fontSize: 12)),
              if (c.fails.isNotEmpty)
                Tooltip(
                  message: c.fails.map((f) => s(f['why'])).take(5).join('\n'),
                  child: TextButton.icon(
                      onPressed: () => giveSheet(context, '$id-failures.xlsx', [
                            ['Order ID', 'Channel', 'Reason'],
                            for (final f in c.fails)
                              [s(f['o']), c.account, s(f['why'])],
                          ]),
                      icon: const Icon(Icons.warning_amber,
                          size: 14, color: AppColors.red),
                      label: Text('${c.fails.length} Failures',
                          style: const TextStyle(
                              fontSize: 11, color: AppColors.red))),
                ),
            ])),
        for (var g = 0; g < 3; g++) ...[
          _cell(_w[4 + g * 2], docs(g, false)),
          _cell(_w[5 + g * 2], docs(g, true)),
        ],
        _cell(
            _w[10],
            TextButton(
                onPressed: all.isEmpty
                    ? null
                    : () => _get('$id-${c.account}', all, 'sheet'),
                child: const Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.download, size: 18),
                  Text('Orders\nSheet',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11)),
                ]))),
      ]),
    );
  }

  /// A phone shows each run as a card: the wide table does not fit it.
  Widget _phoneRun(Map run, List<_ChannelRun> channels) {
    final at = DateTime.fromMillisecondsSinceEpoch(n(run['at']).toInt());
    final id = '${run['id']}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final c in channels)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(12)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.account,
                style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(
                '${whenText(at.millisecondsSinceEpoch)} · '
                '${c.single.length + c.multi.length} orders'
                '${c.fails.isEmpty ? '' : ' · ${c.fails.length} failed'}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (kind, label, _, colour) in _groups)
                for (final (multi, ids) in [(false, c.single), (true, c.multi)])
                  if (ids.isNotEmpty)
                    FilledButton(
                        style:
                            FilledButton.styleFrom(backgroundColor: colour),
                        onPressed: () => _get('$id-${c.account}', ids, kind),
                        child: Text('$label · ${multi ? 'Multi' : 'Single'} '
                            '(${ids.length})')),
              if (c.single.isNotEmpty || c.multi.isNotEmpty)
                OutlinedButton.icon(
                    onPressed: () => _get('$id-${c.account}',
                        [...c.single, ...c.multi], 'sheet'),
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('Orders sheet')),
              if (c.fails.isNotEmpty) ...[
                OutlinedButton(
                    onPressed: () => giveSheet(context, '$id-failures.xlsx', [
                          ['Order ID', 'Channel', 'Reason'],
                          for (final f in c.fails)
                            [s(f['o']), c.account, s(f['why'])],
                        ]),
                    child: const Text('Why it failed')),
                TextButton(
                    onPressed: widget.onReattempt,
                    child: const Text('Try again')),
              ],
            ]),
          ]),
        ),
    ]);
  }

  List<_ChannelRun> _channelsOf(Map run) {
    final lines = ((run['lines'] as List?) ?? const []).cast<Map>();
    final fails = ((run['fails'] as List?) ?? const []).cast<Map>();
    final pieces = <String, num>{}, account = <String, String>{};
    for (final l in lines) {
      pieces[s(l['o'])] = (pieces[s(l['o'])] ?? 0) + n(l['q']);
      account[s(l['o'])] = s(l['a']);
    }
    final names = <String>{
      for (final c in (run['channels'] as List?) ?? const []) '$c',
      ...account.values,
      for (final f in fails) s(f['a']),
    }..remove('');
    return [
      for (final a in names.toList()..sort())
        if (_channel.isEmpty || a == _channel)
          _ChannelRun(a, [
            for (final k in pieces.keys)
              if (account[k] == a && pieces[k]! <= 1) k
          ], [
            for (final k in pieces.keys)
              if (account[k] == a && pieces[k]! > 1) k
          ], [
            for (final f in fails)
              if (s(f['a']) == a) f
          ])
    ];
  }

  String _dayName(int back) {
    if (back < 0) return 'All days';
    final d = DateTime.now().subtract(Duration(days: back));
    final name = back == 0
        ? 'Today'
        : back == 1
            ? 'Yesterday'
            : '$back days ago';
    return '$name (${_months[d.month - 1]} ${d.day})';
  }

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];

  @override
  Widget build(BuildContext context) => AppCard(
        title: 'Auto Processed Orders History',
        child: StreamBuilder(
          stream: col('settings').doc('autoRuns').snapshots(),
          builder: (context, snap) {
            final all = ((snap.data?.data()?['list'] as List?) ?? const [])
                .cast<Map>();
            final channels = {
              for (final r in all)
                for (final c in _allChannels(r)) c
            }.toList()
              ..sort();
            final day = _back < 0
                ? ''
                : ymd(DateTime.now().subtract(Duration(days: _back)));
            final rows = [
              for (final r in all)
                if (day.isEmpty ||
                    ymd(DateTime.fromMillisecondsSinceEpoch(
                            n(r['at']).toInt())) ==
                        day)
                  (r, _channelsOf(r))
            ].where((r) => r.$2.isNotEmpty).toList();
            // The ticks of each column, for its "Select all".
            final columns = <int, Map<String, List<String>>>{};
            for (final (run, list) in rows) {
              for (final c in list) {
                final key = '${run['id']}|${c.account}';
                if (c.single.length + c.multi.length > 0) {
                  (columns[2] ??= {})['$key|channel'] = [
                    ...c.single,
                    ...c.multi
                  ];
                }
                for (var g = 0; g < 3; g++) {
                  for (final (multi, ids) in [
                    (false, c.single),
                    (true, c.multi)
                  ]) {
                    if (ids.isEmpty) continue;
                    (columns[4 + g * 2 + (multi ? 1 : 0)] ??=
                        {})['$key|${_groups[g].$1}|$multi'] = ids;
                  }
                }
              }
            }
            final selected = {for (final v in _picked.values) ...v}.toList();
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        DropdownButton<int>(
                          value: _back,
                          items: [
                            for (var i = -1; i <= 7; i++)
                              DropdownMenuItem(
                                  value: i, child: Text(_dayName(i))),
                          ],
                          onChanged: (v) => setState(() {
                            _back = v!;
                            _picked.clear();
                          }),
                        ),
                        DropdownButton<String>(
                          value: channels.contains(_channel) ? _channel : '',
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('All channels')),
                            for (final c in channels)
                              DropdownMenuItem(value: c, child: Text(c)),
                          ],
                          onChanged: (v) => setState(() {
                            _channel = v!;
                            _picked.clear();
                          }),
                        ),
                        // Ticking is only in the PC table.
                        if (MediaQuery.sizeOf(context).width >= 600)
                        PopupMenuButton<String>(
                          enabled: selected.isNotEmpty,
                          onSelected: (v) => _get('auto-orders', selected, v),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                                value: 'label', child: Text('Labels')),
                            PopupMenuItem(
                                value: 'invoice', child: Text('Invoices')),
                            PopupMenuItem(
                                value: 'both', child: Text('Combined')),
                            PopupMenuItem(
                                value: 'sheet', child: Text('Orders sheet')),
                            PopupMenuItem(value: 'zip', child: Text('ZIP')),
                          ],
                          child: Chip(
                              avatar: const Icon(Icons.arrow_drop_down),
                              label: Text('Actions (${selected.length})')),
                        ),
                      ]),
                  const SizedBox(height: 10),
                  if (MediaQuery.sizeOf(context).width < 600)
                    for (final (run, list) in rows) _phoneRun(run, list)
                  else
                  Scrollbar(
                    controller: _side,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _side,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        decoration: const BoxDecoration(
                            border: Border(left: _line, top: _line)),
                        child: Column(children: [
                          _head(),
                          _subHead(),
                          _selectAll(columns),
                          for (final (run, list) in rows) _run(run, list),
                        ]),
                      ),
                    ),
                  ),
                  if (rows.isEmpty)
                    const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('No auto process run on this day.')),
                ]);
          },
        ),
      );

  Iterable<String> _allChannels(Map run) => <String>{
        for (final c in (run['channels'] as List?) ?? const []) '$c',
        for (final l in (run['lines'] as List?) ?? const []) s((l as Map)['a']),
      }.where((c) => c.isNotEmpty);
}

class _ChannelRun {
  const _ChannelRun(this.account, this.single, this.multi, this.fails);
  final String account;
  final List<String> single, multi;
  final List<Map> fails;
}
