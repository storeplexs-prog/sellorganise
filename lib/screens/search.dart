import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';
import 'order_detail_page.dart';
import 'camera_scan.dart';

/// Search across products and orders. [go] opens a page by its name.
Future<void> openGlobalSearch(
    BuildContext context, ValueChanged<String> go) async {
  final results = await Future.wait([
    col('masterSkus').get(),
    col('orders').get(),
  ]);
  if (!context.mounted) return;

  final items = <(String, IconData, String, String)>[
    for (final d in results[0].docs)
      ('Products', Icons.inventory_2_outlined,
          '${d.id}  ${s(d.data()['name'])}', 'Master SKU'),
    for (final d in results[1].docs.where((d) => !isGhost(d.data())))
      ('All Orders', Icons.local_shipping_outlined, s(d.data()['orderId']),
          [
            'Order',
            s(d.data()['account']),
            s(d.data()['status']),
            s(d.data()['tracking']),
            s(d.data()['retTracking']),
          ].where((x) => x.isNotEmpty).join(' · ')),
  ];

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      var q = '';
      var typed = '';
      void openOrder(String id) {
        Navigator.pop(ctx);
        Navigator.push(context,
            MaterialPageRoute(builder: (_) => OrderDetailPage(id)));
      }

      return StatefulBuilder(builder: (ctx, setS) {
        final found = q.isEmpty
            ? <(String, IconData, String, String)>[]
            : items
                .where((i) => '${i.$3} ${i.$4}'.toLowerCase().contains(q))
                .take(30)
                .toList();
        return Dialog(
          alignment: Alignment.topCenter,
          insetPadding: const EdgeInsets.fromLTRB(16, 70, 16, 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600, maxHeight: 520),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    suffixIcon: cameraButton(ctx, openOrder, once: true),
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Search SKU, order ID or tracking ID…',
                  ),
                  onChanged: (v) => setS(() {
                    typed = v.trim();
                    q = typed.toLowerCase();
                  }),
                  onSubmitted: (v) {
                    if (v.trim().length >= 8) openOrder(v.trim());
                  },
                ),
              ),
              const Divider(height: 1),
              // A tracking ID is only on the saved label, so offer to look.
              if (typed.length >= 8)
                ListTile(
                  leading: const Icon(Icons.receipt_long_outlined,
                      color: AppColors.primary),
                  title: Text('Open order or tracking ID $typed'),
                  onTap: () => openOrder(typed),
                ),
              Flexible(
                child: q.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('Type to search everything.',
                            style: TextStyle(color: AppColors.muted)),
                      )
                    : found.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('Nothing found.',
                                style: TextStyle(color: AppColors.muted)),
                          )
                        : ListView(
                            shrinkWrap: true,
                            children: [
                              for (final f in found)
                                ListTile(
                                  leading: Icon(f.$2, color: AppColors.primary),
                                  title: Text(f.$3,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                  subtitle: Text(f.$4),
                                  onTap: () {
                                    if (f.$1 == 'All Orders') {
                                      openOrder(f.$3);
                                    } else {
                                      Navigator.pop(ctx);
                                      go(f.$1);
                                    }
                                  },
                                ),
                            ],
                          ),
              ),
            ]),
          ),
        );
      });
    },
  );
}
