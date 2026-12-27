import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/logic.dart';
import '../photo.dart';
import '../ui.dart';
import '../widgets.dart';

/// One order in the shipments list: what it is, where it stands and what can
/// be done with it.
class OrderRow extends StatelessWidget {
  const OrderRow(
      {super.key,
      required this.order,
      required this.master,
      required this.stock,
      required this.buttons,
      required this.onTap});
  final Map<String, dynamic> order;
  final Msku? master;

  /// What the stock says, empty once packed.
  final String stock;
  final List<Widget> buttons;
  final VoidCallback onTap;

  Widget _fact(String name, String value) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name,
                style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            Text(value,
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600)),
          ]);

  @override
  Widget build(BuildContext context) {
    final o = order;
    final m = master;
    final qty = n(o['qty']) <= 0 ? 1 : n(o['qty']);
    final payment = s(o['payment']);
    final status = s(o['status']);
    final head = Row(children: [
      Flexible(
        child: Text(s(o['orderId']),
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontWeight: FontWeight.w700, color: AppColors.primary)),
      ),
      const SizedBox(width: 8),
      if (s(o['account']).isNotEmpty) Pill(s(o['account']), AppColors.ink2),
      const Spacer(),
      Pill(status, orderStatusColor(status)),
    ]);
    final product = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SkuPhoto(m?.photo ?? '', size: 52),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(m != null && m.name.isNotEmpty ? m.name : s(o['sku']),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          Text('Channel SKU: ${s(o['sku'])}',
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          Text(
              m == null
                  ? 'Master SKU: not linked'
                  : 'Master SKU: ${m.code}',
              style: TextStyle(
                  fontSize: 12,
                  color: m == null ? AppColors.red : AppColors.muted)),
        ]),
      ),
    ]);
    return HoverLift(
      child: Card(
        margin: const EdgeInsets.fromLTRB(4, 5, 16, 5),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              head,
              const SizedBox(height: 10),
              product,
              const Divider(height: 20),
              Wrap(
                  spacing: 24,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _fact('Quantity', qty.toStringAsFixed(0)),
                    if (n(o['amount']) > 0)
                      _fact('Amount', rs(n(o['amount']))),
                    if (payment.isNotEmpty) _fact('Payment', payment),
                    if (m != null && m.category.isNotEmpty)
                      _fact('Category', m.category),
                    if (s(o['date']).isNotEmpty)
                      _fact('Ordered', s(o['date'])),
                    if (s(o['shipBy']).isNotEmpty)
                      _fact('Ship by', s(o['shipBy'])),
                    if (stock.isNotEmpty)
                      Pill(
                          stock,
                          stock.startsWith('In stock')
                              ? AppColors.green
                              : AppColors.amber),
                    ...buttons,
                  ]),
            ]),
          ),
        ),
      ),
    );
  }
}
