import 'package:flutter/material.dart';

import '../../data.dart';
import '../../label_docs.dart';
import '../../listing_photo.dart';
import '../../ui.dart';
import '../../widgets.dart';
import '../order_detail_page.dart';

/// Orders the Auto Processor got ready, whose label is still to be printed or
/// was printed.
bool isAutoOrder(Map<String, dynamic> o) => o['auto'] == true;

bool isPrinted(Map<String, dynamic> o) => o['labelAt'] != null;

/// Account name -> its order rows, accounts in name order.
Map<String, List<Map<String, dynamic>>> byAccount(
    Iterable<Map<String, dynamic>> rows) {
  final out = <String, List<Map<String, dynamic>>>{};
  for (final o in rows) {
    (out[s(o['account'])] ??= []).add(o);
  }
  return {for (final k in out.keys.toList()..sort()) k: out[k]!};
}

const _colours = [
  AppColors.primary,
  AppColors.amber,
  AppColors.green,
  AppColors.violet,
  AppColors.blue,
  AppColors.red,
];

/// The labels the Auto Processor made, kept apart: one block per account, and
/// the ones already printed on their own tab.
class AutoLabelsPage extends StatefulWidget {
  const AutoLabelsPage({super.key});

  @override
  State<AutoLabelsPage> createState() => _AutoLabelsPageState();
}

class _AutoLabelsPageState extends State<AutoLabelsPage> {
  var _printed = false;
  var _busy = false;

  Future<void> _print(List<Map<String, dynamic>> orders) async {
    setState(() => _busy = true);
    await downloadOrderDocs(context, orders, DocKind.label);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Auto labels')),
        body: QueryList(
          query: col('orders').where('status', isEqualTo: 'Ready to ship'),
          builder: (context, docs) {
            final auto = [
              for (final d in docs)
                if (isAutoOrder(d.data())) d.data()
            ];
            final waiting = auto.where((o) => !isPrinted(o)).toList();
            final done = auto.where(isPrinted).toList();
            final shown = byAccount(_printed ? done : waiting);
            final accounts = byAccount(auto).keys.toList();
            return ListView(padding: const EdgeInsets.all(12), children: [
              Row(children: [
                _tab('To print', waiting.length, false),
                const SizedBox(width: 8),
                _tab('Printed', done.length, true),
              ]),
              if (_busy) const LinearProgressIndicator(),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 60),
                  child: EmptyState(_printed
                      ? 'Nothing printed yet.'
                      : 'All auto labels are printed.'),
                ),
              for (final e in shown.entries)
                ..._block(e.key, e.value,
                    _colours[accounts.indexOf(e.key) % _colours.length]),
            ]);
          },
        ),
      );

  Widget _tab(String name, int count, bool printed) {
    final on = _printed == printed;
    return Expanded(
      child: Material(
        color: on ? AppColors.primary : Colors.white,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.border)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => setState(() => _printed = printed),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(children: [
              Text('$count',
                  style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: on ? Colors.white : AppColors.text)),
              Text(name,
                  style: TextStyle(
                      color: on ? Colors.white : AppColors.muted,
                      fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      ),
    );
  }

  List<Widget> _block(
          String account, List<Map<String, dynamic>> orders, Color colour) =>
      [
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          decoration: BoxDecoration(
              color: colour, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Expanded(
              child: Text('$account\n${orders.length} orders',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w800)),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: Colors.white, foregroundColor: colour),
              onPressed: _busy ? null : () => _print(orders),
              icon: const Icon(Icons.print_rounded, size: 18),
              label: Text(_printed ? 'Print again' : 'Print all'),
            ),
          ]),
        ),
        for (final o in orders)
          Card(
            margin: const EdgeInsets.only(top: 6),
            child: ListTile(
              leading: ListingPhoto(s(o['account']), s(o['sku']), size: 48),
              title: Text('${s(o['sku'])} × ${n(o['qty']).toStringAsFixed(0)}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text([
                s(o['orderId']),
                if (s(o['shipBy']).isNotEmpty) 'Ship by ${s(o['shipBy'])}',
              ].join('\n')),
              trailing: IconButton(
                tooltip: 'Print this label',
                icon: Icon(Icons.print_outlined, color: colour),
                onPressed: _busy ? null : () => _print([o]),
              ),
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => OrderDetailPage(s(o['orderId'])))),
            ),
          ),
      ];
}

/// The home screen's banner: how many auto labels are waiting.
class AutoLabelsBanner extends StatelessWidget {
  const AutoLabelsBanner(this.waiting, {super.key});
  final int waiting;

  @override
  Widget build(BuildContext context) => Material(
        color: waiting > 0 ? AppColors.primary : Colors.white,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: AppColors.border)),
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          leading: Icon(Icons.bolt_rounded,
              size: 32,
              color: waiting > 0 ? Colors.white : AppColors.primary),
          title: Text(
              waiting > 0 ? '$waiting auto labels to print' : 'Auto labels',
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: waiting > 0 ? Colors.white : AppColors.text)),
          subtitle: Text(waiting > 0 ? 'Tap to print' : 'Nothing waiting',
              style: TextStyle(
                  color: waiting > 0
                      ? const Color(0xFFD9D8FF)
                      : AppColors.muted)),
          trailing: Icon(Icons.chevron_right,
              color: waiting > 0 ? Colors.white : AppColors.muted),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const AutoLabelsPage())),
        ),
      );
}
