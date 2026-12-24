import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';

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
    for (final d in results[1].docs)
      ('All Orders', Icons.local_shipping_outlined, s(d.data()['orderId']),
          'Order · ${s(d.data()['account'])} · ${s(d.data()['status'])}'),
  ];

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      var q = '';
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
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search SKUs and order IDs…',
                  ),
                  onChanged: (v) => setS(() => q = v.trim().toLowerCase()),
                ),
              ),
              const Divider(height: 1),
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
                                    Navigator.pop(ctx);
                                    go(f.$1);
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
