import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../data.dart';
import '../../ims/ledger.dart';
import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ui.dart';
import 'bins_page.dart';
import 'categories_page.dart';
import 'low_stock_page.dart';
import 'common.dart';
import 'inventory_page.dart';
import 'kit_page.dart';
import 'links_page.dart';
import 'logs_page.dart';
import 'planning_page.dart';
import 'products_page.dart';
import 'reports_page.dart';
import 'shelf_page.dart';
import 'stock_files_page.dart';
import 'update_page.dart';
import 'uploads_page.dart';
import '../report_upload_page.dart';

const imsMenu = <(String, IconData, List<String>)>[
  ('Inventory', Icons.warehouse_outlined, [
    'Inventory',
    'Update Inventory',
    'Inventory Adjustment Logs',
    'Shelf Mapping',
    'Kit Production',
  ]),
  ('Products', Icons.shopping_cart_outlined, [
    'Products',
    'Bundles',
    'Link Channel SKUs',
    'Product Category',
  ]),
  ('Upload', Icons.upload_outlined, ['Panel Reports', 'Stock Files', ...uploadKinds]),
  ('Reports', Icons.description_outlined, ['Reports Dashboard']),
];

/// IMS tab: inventory management with its own side menu.
class ImsScreen extends StatefulWidget {
  const ImsScreen({super.key, this.page, this.onPage});

  /// When set, only this page is shown, without the IMS side menu.
  final String? page;

  /// Called when a page asks to open another one.
  final ValueChanged<String>? onPage;

  @override
  State<ImsScreen> createState() => _ImsScreenState();
}

class _ImsScreenState extends State<ImsScreen> {
  static const _names = [
    'masterSkus', 'listingMap', 'shelves', 'categories', 'kitJobs', 'accounts',
    'orders'
  ];

  // Remembered while the app is open, so coming back opens the same page.
  static String _page = 'Inventory';

  final _docs = <String, List<Doc>>{};
  final _subs = <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
  String? _error;
  ImsData? _data;
  late String _openGroup = _groupOf(_page);

  static String _groupOf(String page) =>
      imsMenu.firstWhere((g) => g.$3.contains(page)).$1;

  @override
  void initState() {
    super.initState();
    for (final name in _names) {
      final Query<Map<String, dynamic>> q = name == 'kitJobs'
          ? col(name).orderBy('createdAt', descending: true).limit(200)
          // Only new orders can still be holding stock.
          : name == 'orders'
              ? col(name).where('status', isEqualTo: 'Pending')
              : col(name);
      _subs.add(q.snapshots().listen((snap) {
        setState(() {
          _docs[name] = snap.docs;
          if (_docs.length == _names.length) _data = _build();
        });
      }, onError: (Object e) => setState(() => _error = '$e')));
    }
  }

  @override
  void dispose() {
    for (final x in _subs) {
      x.cancel();
    }
    super.dispose();
  }

  ImsData _build() {
    final all = <String, Msku>{};
    for (final x in _docs['masterSkus']!) {
      final m = Msku.fromMap(x.id, x.data());
      all[m.code] = m;
    }
    final shelves = <String>{
      mainShelf,
      for (final x in _docs['shelves']!) s(x.data()['name']),
      for (final m in all.values) ...[
        ...m.inv.keys,
        if (m.shelf.isNotEmpty) m.shelf,
      ],
    }.toList()
      ..sort();
    final acc = [..._docs['accounts']!]
      ..sort((a, b) => n(a.data()['order']).compareTo(n(b.data()['order'])));
    final linked = {
      for (final x in _docs['listingMap']!)
        if (s(x.data()['master']).isNotEmpty)
          '${s(x.data()['account'])}|${s(x.data()['sku'])}'.toLowerCase():
              s(x.data()['master'])
    };
    final holds = <(String, num)>[];
    final blocks = <Hold>[];
    for (final x in _docs['orders']!) {
      final o = x.data();
      if (s(o['stockMove']).isNotEmpty) continue;
      final sku = s(o['sku']).trim();
      final code = linked['${s(o['account'])}|$sku'.toLowerCase()] ??
          findCode(sku, all.keys);
      if (code == null) continue;
      final qty = n(o['qty']) <= 0 ? 1 : n(o['qty']);
      holds.add((code, qty));
      final at = o['createdAt'];
      blocks.add(Hold(code, qty, s(o['account']), s(o['orderId']),
          at is Timestamp ? at.toDate() : null));
    }
    return ImsData(
      holds: holds,
      blocks: blocks,
      all: all,
      links: [
        for (final x in _docs['listingMap']!)
          ChannelLink(x.id, s(x.data()['sku']), s(x.data()['account']),
              s(x.data()['master']), s(x.data()['title']), x.data()['archived'] == true),
      ],
      shelves: shelves,
      categories: {
        for (final x in _docs['categories']!)
          s(x.data()['name']): x.data()['gst'] == null
              ? ''
              : qtyText(n(x.data()['gst'])),
      },
      jobs: [
        for (final x in _docs['kitJobs']!)
          KitJob(
              x.id,
              s(x.data()['code']),
              n(x.data()['qty']),
              s(x.data()['status']),
              s(x.data()['by']),
              (x.data()['createdAt'] as Timestamp?)?.toDate()),
      ],
      accounts: acc.map((x) => s(x.data()['name'])).toSet().toList(),
    );
  }

  void _go(String page) {
    if (widget.page != null) {
      widget.onPage?.call(page);
      return;
    }
    setState(() {
      _page = page;
      _openGroup = _groupOf(page);
    });
  }

  Widget _body(ImsData d) => switch (_page) {
        'Inventory' => InventoryPage(d, go: _go),
        'Update Inventory' => UpdatePage(d, go: _go),
        'Inventory Adjustment Logs' => LogsPage(d, go: _go),
        'Shelf Mapping' => ShelfPage(d, go: _go),
        'Kit Production' => KitPage(d),
        'Products' => ProductsPage(d,
            key: const ValueKey('products'), bundles: false, go: _go),
        'Bundles' => ProductsPage(d,
            key: const ValueKey('bundles'), bundles: true, go: _go),
        'Link Channel SKUs' => LinksPage(d, go: _go),
        'Product Category' => CategoriesPage(d),
        'Bins' => BinsPage(d),
        'Low Stock' => LowStockPage(d, go: _go),
        'Inventory Planning' => PlanningPage(d),
        'Reports Dashboard' => ReportsPage(d),
        'Panel Reports' => const ReportUploadPage(),
        'Stock Files' => StockFilesPage(d),
        _ => UploadsPage(d, _page, key: ValueKey(_page)),
      };

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (widget.page != null) _page = widget.page!;
    final body = _error != null
        ? EmptyNote('Could not load data:\n$_error')
        : d == null
            ? const Center(child: CircularProgressIndicator())
            : Appear(key: ValueKey(_page), child: _body(d));
    if (widget.page != null) return body;
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth >= 860) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _SideMenu(
              page: _page,
              openGroup: _openGroup,
              onGroup: (g) =>
                  setState(() => _openGroup = _openGroup == g ? '' : g),
              onPage: _go),
          Expanded(child: body),
        ]);
      }
      return Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Material(
            color: AppColors.ink,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _openSheet,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  const Icon(Icons.menu, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(_page,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700)),
                  ),
                  const Icon(Icons.expand_more, color: Colors.white70),
                ]),
              ),
            ),
          ),
        ),
        Expanded(child: body),
      ]);
    });
  }

  Future<void> _openSheet() async {
    final p = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          for (final (g, icon, pages) in imsMenu) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
              child: Row(children: [
                Icon(icon, size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(g, style: const TextStyle(fontWeight: FontWeight.w800)),
              ]),
            ),
            for (final x in pages)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.only(left: 46, right: 20),
                title: Text(x, style: const TextStyle(fontSize: 14.5)),
                selected: x == _page,
                onTap: () => Navigator.pop(ctx, x),
              ),
          ],
        ],
      ),
    );
    if (p != null && mounted) _go(p);
  }
}

class _SideMenu extends StatelessWidget {
  const _SideMenu(
      {required this.page,
      required this.openGroup,
      required this.onGroup,
      required this.onPage});
  final String page;
  final String openGroup;
  final ValueChanged<String> onGroup;
  final ValueChanged<String> onPage;

  @override
  Widget build(BuildContext context) => Container(
        width: 236,
        margin: const EdgeInsets.fromLTRB(28, 12, 0, 16),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: AppColors.night,
          borderRadius: BorderRadius.circular(20),
          boxShadow: AppColors.softShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 10),
            children: [
              for (final (g, icon, pages) in imsMenu) ...[
                InkWell(
                  onTap: () => onGroup(g),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                    child: Row(children: [
                      Icon(icon, color: AppColors.accent, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(g,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800)),
                      ),
                      Icon(
                          openGroup == g
                              ? Icons.expand_less
                              : Icons.expand_more,
                          color: Colors.white54,
                          size: 20),
                    ]),
                  ),
                ),
                if (openGroup == g)
                  for (final x in pages)
                    InkWell(
                      onTap: () => onPage(x),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        padding: const EdgeInsets.fromLTRB(40, 9, 8, 9),
                        width: double.infinity,
                        decoration: BoxDecoration(
                          gradient: x == page ? AppColors.brand : null,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(x,
                            style: TextStyle(
                                fontSize: 13.5,
                                color: x == page
                                    ? Colors.white
                                    : Colors.white70,
                                fontWeight: x == page
                                    ? FontWeight.w700
                                    : FontWeight.w500)),
                      ),
                    ),
              ],
            ],
          ),
        ),
      );
}
