import 'package:flutter/material.dart';

import '../bulk.dart';
import '../data.dart';
import '../ims/files.dart';
import '../widgets.dart';
import 'invi_extras.dart';

const returnTabs = ['Open', 'Received', 'Claim raised'];

/// Returns still not received this many days after the order date.
const int overdueDays = 30;

bool isOverdue(Map<String, dynamic> o, DateTime now) {
  final date = parseDate(o['date']);
  return returnTab(o) == 'Open' &&
      date != null &&
      now.difference(date).inDays > overdueDays;
}

/// Which tab a returned order sits in, or null when it is not a return.
String? returnTab(Map<String, dynamic> o) {
  if (s(o['status']) != 'RTO' && s(o['status']) != 'Customer return') {
    return null;
  }
  if (s(o['claim']).isNotEmpty) return 'Claim raised';
  return s(o['received']).isEmpty ? 'Open' : 'Received';
}

class ReturnsPage extends StatefulWidget {
  const ReturnsPage({super.key});

  @override
  State<ReturnsPage> createState() => _ReturnsPageState();
}

class _ReturnsPageState extends State<ReturnsPage> {
  final _picked = <String>{};
  final _code = TextEditingController();
  final _focus = FocusNode();
  String _find = '';
  DateTimeRange? _range;

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _receive(List<Doc> docs, String raw) async {
    final code = raw.trim().toLowerCase();
    _code.clear();
    _focus.requestFocus();
    final hit = [
      for (final d in docs)
        if (s(d.data()['orderId']).toLowerCase() == code &&
            returnTab(d.data()) == 'Open')
          d.reference
    ];
    if (hit.isEmpty) {
      toast(context, 'No open return with order ID $raw');
      return;
    }
    await writeMany(hit, {'received': today()});
    if (mounted) toast(context, 'Received $raw');
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: returnTabs.length + 1,
        child: QueryList(
          query: col('orders')
              .where('status', whereIn: ['RTO', 'Customer return']),
          builder: (context, docs) => Column(children: [
            TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  for (final t in returnTabs)
                    Tab(
                        text:
                            '$t (${orderCount(docs.map((d) => d.data()).where((o) => returnTab(o) == t))})'),
                  Tab(
                      text:
                          'Overdue (${orderCount(docs.map((d) => d.data()).where((o) => isOverdue(o, DateTime.now())))})')
                ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: TextField(
                controller: _code,
                focusNode: _focus,
                onChanged: (v) => setState(() {
                  _find = v.trim().toLowerCase();
                  _picked.clear();
                }),
                onSubmitted: (v) {
                  setState(() => _find = '');
                  _receive(docs, v);
                },
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.qr_code_scanner),
                    hintText: 'Search order ID or SKU. Press Enter to receive'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                    onPressed: () async {
                      final r = await showDateRangePicker(
                          context: context,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now(),
                          initialDateRange: _range);
                      if (r != null) setState(() => _range = r);
                    },
                    icon: const Icon(Icons.date_range, size: 18),
                    label: Text(_range == null
                        ? 'Order date'
                        : '${ymd(_range!.start)} to ${ymd(_range!.end)}')),
                if (_range != null)
                  TextButton(
                      onPressed: () => setState(() => _range = null),
                      child: const Text('All dates')),
                OutlinedButton(
                    onPressed: () => needsApi(context, 'Generate start OTC'),
                    child: const Text('Generate start OTC')),
                OutlinedButton(
                    onPressed: () => needsApi(context, 'Returns OTP'),
                    child: const Text('Returns OTP')),
              ]),
            ),
            Expanded(
              child: TabBarView(children: [
                for (final t in returnTabs)
                  _list([
                    for (final d in docs)
                      if (returnTab(d.data()) == t && _found(d.data())) d
                  ], t),
                _list([
                  for (final d in docs)
                    if (isOverdue(d.data(), DateTime.now()) && _found(d.data()))
                      d
                ], 'Open')
              ]),
            ),
          ]),
        ),
      );

  bool _found(Map<String, dynamic> o) {
    final date = s(o['date']);
    if (_range != null &&
        (date.length < 10 ||
            date.substring(0, 10).compareTo(ymd(_range!.start)) < 0 ||
            date.substring(0, 10).compareTo(ymd(_range!.end)) > 0)) {
      return false;
    }
    return '${s(o['orderId'])} ${s(o['sku'])}'.toLowerCase().contains(_find);
  }

  Widget _list(List<Doc> list, String tab) {
    if (list.isEmpty) return const EmptyState('No returns here.',
          icon: Icons.assignment_return_outlined,
          hint: 'Returns from your uploads appear on this list.');
    Future<bool> mark(List<Doc> r, Map<String, dynamic> v) async {
      await writeMany(r.map((d) => d.reference), v);
      return true;
    }

    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      BulkBar<Doc>(
        rows: list,
        keyOf: (d) => d.id,
        picked: _picked,
        onChanged: () => setState(() {}),
        actions: [
          if (tab == 'Open')
            BulkAction('Received', Icons.check,
                (r) => mark(r, {'received': today()})),
          BulkAction('Damaged', Icons.broken_image_outlined, (r) async {
            if (!await confirm(context, 'Mark ${r.length} returns damaged?')) {
              return false;
            }
            return mark(r, {
              'status': 'Customer return',
              'damaged': true,
              'received': today()
            });
          }),
          if (tab != 'Claim raised')
            BulkAction('Claim raised', Icons.flag_outlined,
                (r) => mark(r, {'claim': today()})),
          BulkAction('Excel', Icons.download, (r) async {
            await giveSheet(context, 'returns-${today()}.xlsx', [
              ['Order ID', 'Account', 'SKU', 'Qty', 'Amount', 'Type', 'Received', 'Claim'],
              for (final d in r)
                [
                  for (final k in [
                    'orderId', 'account', 'sku', 'qty', 'amount', 'status',
                    'received', 'claim'
                  ])
                    d.data()[k]
                ],
            ]);
            return false;
          }),
        ],
      ),
      for (final d in list)
        Pickable(
          id: d.id,
          picked: _picked,
          onChanged: () => setState(() {}),
          child: Card(
            margin: const EdgeInsets.fromLTRB(4, 4, 16, 4),
            child: ListTile(
              title: Text(
                  '${s(d.data()['sku'])} × ${n(d.data()['qty']).toStringAsFixed(0)}'),
              subtitle: Text(
                  '${s(d.data()['orderId'])} · ${s(d.data()['account'])}'),
              trailing: Pill(
                  s(d.data()['status']), orderStatusColor(s(d.data()['status']))),
            ),
          ),
        ),
    ]);
  }
}
