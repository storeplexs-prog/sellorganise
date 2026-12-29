
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../auto.dart';
import '../../data.dart';
import '../../last_page.dart';
import '../../processor.dart';
import '../../team.dart';
import '../../ui.dart';
import '../help.dart';
import '../ops_board.dart' show isUpcoming;
import '../process_screen.dart'
    show inShipTab, loadShipStock, orderProblem, shipmentTabs;
import '../../bulk.dart' show writeMany;
import '../../popup.dart';
import '../../rtd.dart';
import '../../ims/logic.dart' show Msku;
import '../../update_check.dart';
import '../../widgets.dart';
import '../labels_screen.dart';
import 'auto_labels.dart';
import 'flipkart_hub.dart';
import 'phone_tools.dart';
import '../order_detail_page.dart';
import '../returns_page.dart' show returnTab;
import '../settings_screen.dart';
import '../team_screen.dart';
import 'actions.dart';
import 'scan_tab.dart';
import '../../listing_photo.dart';
import '../account_page.dart';
import '../camera_scan.dart';
import '../connection_warning.dart';
import '../expenses_page.dart';
import '../../label_docs.dart';
import '../flipkart_labels.dart';
import '../sales_page.dart';
import '../../usb_print.dart';
import '../sync_button.dart';
import '../../ims/order_logic.dart' show fromApi;

/// The phone app: the camera in the middle, and every tool one tap away.
class MobileShell extends StatefulWidget {
  const MobileShell({super.key});

  @override
  State<MobileShell> createState() => _MobileShellState();
}

const _home = 0, _orders = 1, _scan = 2, _labels = 3, _more = 4;

class _MobileShellState extends State<MobileShell> {
  // Without orders, the phone starts on the tools.
  int _tab = canSee('Orders') ? _home : _more;
  ScanMode _mode = ScanMode.pack;
  String _status = 'New';
  late final _stock = loadShipStock();
  // Order rows ticked for one download.
  final _ticked = <String>{};
  // The label sorter is a web view: keep it once opened so work is not lost.
  bool _labelsOpened = false;
  final _auto = AutoStock();
  final _processor = AutoProcessor();
  VoidCallback? _stopUpdates;
  // An upcoming order opens by the clock, with nothing changing in the data.
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && (_tab == _home || _tab == _orders)) setState(() {});
    });
    seedIfEmpty().then((_) {
      if (mounted) {
        _auto.start();
        _processor.start();
      }
    }).catchError((Object e) {
      debugPrint('Seed failed: $e');
    });
    // The email's "Download labels" link names a page of the PC menu.
    final asked = lastPage();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _stopUpdates = watchForUpdates(context);
      if (asked == 'Label Generation' && canSee('Orders')) {
        _push(const AutoLabelsPage());
      }
    });
  }

  @override
  void dispose() {
    _auto.stop();
    _processor.stop();
    _stopUpdates?.call();
    _clock?.cancel();
    super.dispose();
  }

  void _go(int tab) => setState(() {
        if (tab != _more && !canSee('Orders')) return;
        _tab = tab;
        if (tab == _labels) _labelsOpened = true;
      });

  void _startScan(ScanMode mode) {
    _mode = mode;
    _go(_scan);
  }

  void _push(Widget w) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: _tab == _home
            ? null
            : AppBar(
                title: Text(
                    const ['', 'Orders', 'Scan', 'Label sorter', 'All tools'][_tab])),
        floatingActionButton: _tab == _home || _tab == _more
            ? FloatingActionButton(
                tooltip: 'Help',
                onPressed: () => openHelp(context, null),
                child: const Icon(Icons.chat_bubble_outline))
            : null,
        body: SafeArea(
          child: Stack(children: [
            if (_labelsOpened)
              Offstage(
                  offstage: _tab != _labels,
                  child: const Column(children: [
                    LabelShortcuts(),
                    Expanded(child: LabelsScreen()),
                  ])),
            if (_tab == _home) _homeTab(),
            if (_tab == _orders) _ordersTab(),
            // Built only while shown, so the camera is off elsewhere.
            if (_tab == _scan) ScanTab(key: ValueKey(_mode), start: _mode),
            if (_tab == _more) _moreTab(),
          ]),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) {
            if (i == _scan) _mode = ScanMode.pack;
            _go(i);
          },
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: 'Home'),
            NavigationDestination(
                icon: Icon(Icons.shopping_bag_outlined),
                selectedIcon: Icon(Icons.shopping_bag),
                label: 'Orders'),
            NavigationDestination(
                icon: CircleAvatar(
                    radius: 22,
                    backgroundColor: AppColors.primary,
                    child: Icon(Icons.qr_code_scanner, color: Colors.white)),
                label: 'Scan'),
            NavigationDestination(
                icon: Icon(Icons.print_outlined),
                selectedIcon: Icon(Icons.print),
                label: 'Labels'),
            NavigationDestination(
                icon: Icon(Icons.apps_outlined),
                selectedIcon: Icon(Icons.apps),
                label: 'Tools'),
          ],
        ),
      );

  Widget _homeTab() => QueryList(
        query: col('orders').where('status',
            whereIn: ['Pending', 'Ready to ship', 'RTO', 'Customer return']),
        builder: (context, docs) {
          int ids(bool Function(Map<String, dynamic>) test) => {
                for (final d in docs)
                  if (test(d.data())) s(d.data()['orderId'])
              }.length;
          final now = DateTime.now();
          final pack = ids(
              (o) => s(o['status']) == 'Pending' && !isUpcoming(o, now));
          // Parcels of an API account are marked shipped by the marketplace.
          final hand =
              ids((o) => s(o['status']) == 'Ready to ship' && !fromApi(o));
          final back = ids((o) => returnTab(o) == 'Open');
          final name =
              nameFromEmail(FirebaseAuth.instance.currentUser?.email);
          final sent = ids((o) => s(o['status']) == 'Ready to ship');
          return ListView(padding: const EdgeInsets.all(16), children: [
            if (seesOrders) const ConnectionWarning(),
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                  gradient: AppColors.night,
                  borderRadius: BorderRadius.circular(26)),
              child: Column(children: [
                Text('${greeting()}, $name',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 16),
                SizedBox(
                  width: 156,
                  height: 156,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(
                        begin: 0,
                        end: pack + sent == 0 ? 0 : sent / (pack + sent)),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, child) =>
                        Stack(fit: StackFit.expand, children: [
                      CircularProgressIndicator(
                          value: v,
                          strokeWidth: 11,
                          color: AppColors.accent,
                          backgroundColor: const Color(0x22FFFFFF)),
                      child!,
                    ]),
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('${pack + hand}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 46,
                                  fontWeight: FontWeight.w800)),
                          const Text('to send',
                              style: TextStyle(color: Color(0xFFC9CAE8))),
                        ]),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 62,
              child: FilledButton.icon(
                  onPressed: () => _startScan(ScanMode.pack),
                  icon: const Icon(Icons.qr_code_scanner, size: 28),
                  label: Text('Scan and pack  ($pack)',
                      style: const TextStyle(fontSize: 17))),
            ),
            if (canSee('Purchases & Expenses')) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 56,
                child: FilledButton.tonalIcon(
                    onPressed: () => addKharcha(context),
                    icon: const Icon(Icons.add_a_photo_outlined),
                    label: const Text('Add Kharcha',
                        style: TextStyle(fontSize: 17))),
              ),
            ],
            if (canSee('Orders')) ...[
              const SizedBox(height: 8),
              const SyncNowButton(),
            ],
            if (seesOrders) ...[
              const SizedBox(height: 12),
              const SalesBanner(),
            ],
            if (canSee('Orders')) ...[
              const SizedBox(height: 12),
              AutoLabelsBanner(ids((o) =>
                  s(o['status']) == 'Ready to ship' &&
                  isAutoOrder(o) &&
                  !isPrinted(o))),
            ],
            const SizedBox(height: 12),
            const FlipkartHub(),
            const SizedBox(height: 12),
            AppCard(
                title: 'Quick tools',
                child: ToolGrid([
                  for (final t in phoneShortcuts)
                    if (canSeeTool(t)) t
                ])),
            const SizedBox(height: 16),
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text('Today\'s work',
                  style:
                      TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            _job('Pack orders', pack, Icons.inventory_2_outlined,
                AppColors.amber, () => _startScan(ScanMode.pack), 1),
            _job('Hand over to courier', hand, Icons.local_shipping_outlined,
                AppColors.blue, () => _startScan(ScanMode.handover), 2),
            if (canSee('Returns'))
              _job('Receive returns', back, Icons.assignment_return_outlined,
                  AppColors.red, () => _startScan(ScanMode.receive), 3),
          ]);
        },
      );

  Widget _job(String title, int? count, IconData icon, Color color,
          VoidCallback onTap, int order) =>
      Appear(
        order: order,
        child: Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            leading: CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(icon, color: color)),
            title: Text(title,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            trailing: count == null
                ? const Icon(Icons.chevron_right)
                : Text('$count',
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: color)),
            onTap: onTap,
          ),
        ),
      );

  Widget _ordersTab() => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            textInputAction: TextInputAction.search,
            onSubmitted: (v) {
              if (v.trim().isNotEmpty) _push(OrderDetailPage(v.trim()));
            },
            decoration: InputDecoration(
                suffixIcon: cameraButton(
                    context, (v) => _push(OrderDetailPage(v.trim())),
                    once: true),
                prefixIcon: const Icon(Icons.search),
                hintText: 'Order or tracking ID'),
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: _stock,
            builder: (context, stock) => QueryList(
              key: ValueKey(_after.contains(_status) ? _status : 'shipments'),
              // The same orders as Shipments on PC, so the counts match.
              query: _after.contains(_status)
                  ? col('orders')
                      .where('status', isEqualTo: _status)
                      .limit(200)
                  : col('orders').where('status', whereIn: [
                      'Pending', 'Ready to ship', 'Shipped',
                      'Cancelled', 'RTO', 'Customer return'
                    ]),
              builder: (context, all) {
                final now = DateTime.now();
                final (masters, links) = stock.data ??
                    (const <String, Msku>{}, const <String, String>{});
                bool on(Map<String, dynamic> o, String tab) =>
                    _after.contains(tab)
                        ? s(o['status']) == tab
                        : inShipTab(
                            o,
                            tab,
                            now,
                            (o) => stock.hasData
                                ? orderProblem(o, masters, links)
                                : '');
                final docs = [
                  for (final d in all)
                    if (on(d.data(), _status)) d
                ];
                final counts = {
                  if (!_after.contains(_status))
                    for (final tab in shipmentTabs)
                      tab: orderCount(oncePerLine([
                        for (final d in all)
                          if (on(d.data(), tab)) d.data()
                      ]))
                };
                final chips = SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    for (final st in [...shipmentTabs, ..._after])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                            label: Text(counts[st] == null
                                ? st
                                : '$st (${counts[st]})'),
                            selected: _status == st,
                            onSelected: (_) => setState(() {
                                  _status = st;
                                  _ticked.clear();
                                })),
                      ),
                  ]),
                );
              final labels =
                  const {'Ready to ship', 'Manifest', 'Dispatched'}
                      .contains(_status);
              final chosen = [
                for (final d in docs)
                  if (_ticked.contains(d.id)) d.data()
              ];
              final left = [
                for (final d in docs)
                  if (d.data()['labelAt'] == null) d.data()
              ];
              Future<void> take(List<Map<String, dynamic>> orders) async {
                await downloadOrderDocs(context, orders, DocKind.label);
                if (mounted) setState(_ticked.clear);
              }

              final list = docs.isEmpty
                  ? const EmptyState('No orders here.')
                  : ListView.builder(
                    itemCount: docs.length,
                    itemBuilder: (context, i) {
                      final o = docs[i].data();
                      return Card(
                        margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                        child: ListTile(
                          leading: Row(mainAxisSize: MainAxisSize.min, children: [
                            if (labels)
                              Checkbox(
                                  value: _ticked.contains(docs[i].id),
                                  onChanged: (v) => setState(() => v == true
                                      ? _ticked.add(docs[i].id)
                                      : _ticked.remove(docs[i].id))),
                            ListingPhoto(s(o['account']), s(o['sku']), size: 44),
                          ]),
                          title: Text(
                              '${s(o['sku'])} × ${n(o['qty']).toStringAsFixed(0)}'),
                          subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(s(o['orderId'])),
                                if (_status != 'Upcoming')
                                  LabelMark(o['labelAt']),
                              ]),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () =>
                              _push(OrderDetailPage(s(o['orderId']))),
                        ),
                      );
                    });
              return Column(children: [
                chips,
                Expanded(child: list),
                if (_status == 'Ready to ship' && docs.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                          onPressed: () => _rtd([
                                for (final d in docs)
                                  if (chosen.isEmpty ||
                                      _ticked.contains(d.id))
                                    d
                              ]),
                          icon: const Icon(Icons.local_shipping_outlined,
                              size: 18),
                          label: Text(chosen.isEmpty
                              ? 'Mark all RTD (${docs.length})'
                              : 'Mark RTD (${chosen.length})')),
                    ),
                  ),
                if (_status == 'New' && docs.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: FilledButton.icon(
                        onPressed: () => _push(const FlipkartLabelsPage()),
                        icon: const Icon(Icons.print_rounded, size: 18),
                        label: const Text('Pack and make Flipkart labels')),
                  ),
                if (labels && docs.isNotEmpty)
                  Padding(
                    // Room for the buttons to wrap on a small phone.
                    padding: const EdgeInsets.all(10),
                    child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.icon(
                              onPressed: chosen.isEmpty && left.isEmpty
                                  ? null
                                  : () => take(chosen.isEmpty ? left : chosen),
                              icon: const Icon(Icons.download_rounded,
                                  size: 18),
                              label: Text(chosen.isNotEmpty
                                  ? 'Download labels (${chosen.length})'
                                  : left.isNotEmpty
                                      ? 'Download all new (${left.length})'
                                      : 'All downloaded')),
                          OutlinedButton(
                              onPressed: () => setState(() {
                                    final all = chosen.length == docs.length;
                                    _ticked.clear();
                                    if (!all) {
                                      _ticked.addAll(
                                          [for (final d in docs) d.id]);
                                    }
                                  }),
                              child: Text(chosen.length == docs.length
                                  ? 'Clear'
                                  : 'Select all')),
                        ]),
                  ),
              ]);
              },
            ),
          ),
        ),
      ]);

  /// The orders that are past the Shipments tabs.
  static const _after = ['Delivered', 'Cancelled', 'RTO', 'Customer return'];

  /// Ready to dispatch by hand: the panel first, then the app.
  Future<void> _rtd(List<Doc> r) async {
    if (!await confirm(
        context,
        'Mark ${r.length} order lines ready to dispatch? Flipkart orders are '
        'marked on the panel too.')) {
      return;
    }
    try {
      final rtd = await readyOnPanel([for (final d in r) d.data()]);
      await writeMany([
        for (final d in r)
          if (rtd.ready.contains(s(d.data()['orderId']))) d.reference
      ], {
        'manifest': today()
      });
      if (!mounted) return;
      setState(_ticked.clear);
      showPopup(context, rtd.said.join('\n'), wrong: rtd.ready.isEmpty);
    } catch (e) {
      if (mounted) toast(context, 'Not done: $e');
    }
  }

  Widget _moreTab() => ListView(padding: const EdgeInsets.all(12), children: [
        for (final (group, tools) in phoneTools)
          if (tools.any((t) => canSeeTool(t.$1))) ...[
            AppCard(
                title: group,
                child: ToolGrid([
                  for (final t in tools)
                    if (canSeeTool(t.$1)) t.$1
                ])),
            const SizedBox(height: 10),
          ],
        Card(
          child: Column(children: [
            if (me?.isAdmin == true)
              ListTile(
                leading: const Icon(Icons.group_outlined),
                title: const Text('Team & logins'),
                onTap: () => _push(const TeamScreen()),
              ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('My Account'),
              onTap: () => _push(const AccountPage()),
            ),
            ListTile(
              leading: const Icon(Icons.usb_rounded),
              title: const Text('USB printer'),
              onTap: () => _push(const UsbPrinterPage()),
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Settings'),
              onTap: () => _push(const SettingsScreen()),
            ),
          ]),
        ),
      ]);
}
