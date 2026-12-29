import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auto.dart';
import '../data.dart';
import '../last_page.dart';
import '../otp.dart';
import '../processor.dart';
import '../team.dart';
import '../ui.dart';
import 'help.dart';
import '../update_check.dart';
import 'api_screen.dart';
import 'batch_page.dart';
import 'daily_report.dart';
import 'dashboard_screen.dart';
import 'dispatch_page.dart';
import 'expenses_page.dart';
import 'batch_processing_page.dart';
import 'label_generation_page.dart';
import 'ims/ims_screen.dart';
import 'ims/uploads_page.dart';
import 'labels_screen.dart';
import 'order_reports_page.dart';
import 'orders_screen.dart';
import 'process_screen.dart';
import 'processor_page.dart';
import 'putaway_page.dart';
import 'returns_page.dart';
import 'saved_labels_page.dart';
import 'scan_page.dart';
import 'search.dart';
import 'settings_screen.dart';
import 'listings_page.dart';
import 'team_screen.dart';
import '../team.dart' show canSee, seesOrders;
import 'account_page.dart';
import '../popup.dart';

/// The menu: groups and their pages.
const appMenu = <(String, IconData, List<String>)>[
  ('Dashboard', Icons.space_dashboard_outlined, ['Dashboard']),
  ('Orders', Icons.shopping_bag_outlined, [
    'Shipments', 'Auto Processor', 'All Orders', 'Picklists', 'Manifests', 'Scan & Pack',
    'Pack Verification', 'Dispatch Verification', 'Batch Processing',
    'Label Generation', 'Labels',
    'Saved Labels',
  ]),
  ('Returns', Icons.assignment_return_outlined, ['Channel Returns', 'Putaway']),
  ('Inventory', Icons.warehouse_outlined, [
    'Inventory', 'Update Inventory', 'Inventory Adjustment Logs',
    'Shelf Mapping', 'Bins', 'Low Stock', 'Inventory Planning',
    'Kit Production',
  ]),
  ('Products', Icons.sell_outlined,
      ['Products', 'Bundles', 'Link Channel SKUs', 'Product Category']),
  ('Upload', Icons.upload_outlined, ['Panel Reports', 'Stock Files', ...uploadKinds]),
  ('Reports', Icons.insert_chart_outlined,
      ['Order Reports', 'Reports Dashboard']),
  ('Channels', Icons.hub_outlined, ['Channels', 'Listings']),
  ('Purchases & Expenses', Icons.receipt_long_outlined,
      ['Purchases & Expenses']),
];

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  String _page = 'Dashboard';
  String _open = 'Dashboard';
  bool _over = false;
  // Pinned: the menu stays open. Otherwise it opens only under the mouse.
  bool _pinned = false;
  // The group whose pages are showing beside the menu, and where its row is.
  String _fly = '';
  double _flyTop = 0;
  Timer? _flyClose;
  final _auto = AutoStock();
  final _processor = AutoProcessor();
  VoidCallback? _stopUpdates;
  Timer? _sync;
  bool _syncing = false;

  /// Asks the sync script to check the channels now. Only while the app is on
  /// screen; the script's own timer covers the rest of the day.
  Future<void> _checkChannels() async {
    final life = WidgetsBinding.instance.lifecycleState;
    if (_syncing ||
        !canSee('Orders') ||
        life == AppLifecycleState.hidden ||
        life == AppLifecycleState.paused) {
      return;
    }
    _syncing = true;
    try {
      await mailService({'action': 'api_check'});
    } catch (e) {
      debugPrint('Channel check: $e');
    } finally {
      _syncing = false;
    }
  }

  @override
  void dispose() {
    _auto.stop();
    _processor.stop();
    _sync?.cancel();
    _flyClose?.cancel();
    _stopUpdates?.call();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _pinned = p.getBool('menuPinned') ?? false);
    }).catchError((Object e) {
      debugPrint('Menu pin: $e');
    });
    // After a refresh, open the page that was open.
    final kept = lastPage();
    for (final g in appMenu) {
      if (g.$3.contains(kept) && canOpen(g.$1)) {
        _page = kept;
        _open = g.$1;
      }
    }
    var ticks = 0;
    _sync = Timer.periodic(const Duration(seconds: 30), (_) {
      // Every 5 minutes: Google limits how many calls the script may make a day.
      if (++ticks % 10 == 0) _checkChannels();
      if (seesOrders) runDailyReport(context);
    });
    seedIfEmpty().then((_) {
      if (mounted) {
        _auto.start();
        _processor.start();
      }
    }).catchError((Object e) {
      debugPrint('Seed failed: $e');
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _stopUpdates = watchForUpdates(context);
    });
  }

  void _go(String page) {
    final group = appMenu.firstWhere((g) => g.$3.contains(page)).$1;
    // Dashboard and help links must not get round a person's access.
    if (!canOpen(group)) {
      showPopup(context, 'Ask your admin for $group access.', wrong: true);
      return;
    }
    setState(() {
      keepPage(page);
      _page = page;
      _open = group;
    });
  }

  void _search() {
    // Search looks through orders.
    if (seesOrders) openGlobalSearch(context, _go);
  }

  void _push(Widget w) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => w));

  Widget _body() => switch (_page) {
        'Dashboard' => DashboardScreen(onOpen: _go),
        'Shipments' => const ProcessScreen(embedded: true),
        'Auto Processor' => const ProcessorPage(),
        'All Orders' => const OrdersScreen(),
        'Picklists' => const BatchPage(key: ValueKey('pick'), manifests: false),
        'Manifests' => const BatchPage(key: ValueKey('man'), manifests: true),
        'Scan & Pack' => const ScanPage(key: ValueKey('scan'), verify: false),
        'Pack Verification' =>
          const ScanPage(key: ValueKey('verify'), verify: true),
        'Dispatch Verification' => const DispatchPage(),
        'Batch Processing' => const BatchProcessingPage(),
        'Label Generation' => const LabelGenerationPage(),
        'Labels' => LabelsScreen(
            onStockFile:
                canSee('Upload') ? () => _go('Stock Files') : null),
        'Saved Labels' => const SavedLabelsPage(),
        'Channel Returns' => const ReturnsPage(),
        'Purchases & Expenses' => const ExpensesPage(),
        'Putaway' => const PutawayPage(),
        'Order Reports' => const OrderReportsPage(),
        'Channels' => canSee('Channels')
            ? const ApiScreen(embedded: true)
            : const Center(child: Text('Ask your admin for Channels access.')),
        'Listings' => canSee('Listings')
            ? const ListingsPage()
            : const Center(child: Text('Ask your admin for Listings access.')),
        _ => ImsScreen(page: _page, onPage: _go),
      };

  void _showFly(String group, BuildContext row) {
    _flyClose?.cancel();
    final box = row.findRenderObject() as RenderBox?;
    setState(() {
      _fly = group;
      _flyTop = box?.localToGlobal(Offset.zero).dy ?? 0;
    });
  }

  /// A moment's grace, so the mouse can cross from the row to its pages.
  void _leaveFly() {
    _flyClose?.cancel();
    _flyClose = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _fly = '');
    });
  }

  /// The pages of one group, beside the menu. Long groups take two columns,
  /// so nothing needs scrolling.
  Widget _flyout(double left, double height) {
    final pages = appMenu.firstWhere((g) => g.$1 == _fly).$3;
    final two = pages.length > 7;
    final rows = two ? (pages.length + 1) ~/ 2 : pages.length;
    final tall = rows * 40.0 + 52;
    final top = _flyTop.clamp(8.0, (height - tall - 8).clamp(8.0, height));
    return Positioned(
      left: left + 6,
      top: top,
      child: MouseRegion(
        onEnter: (_) => _flyClose?.cancel(),
        onExit: (_) => _leaveFly(),
        child: Material(
          color: AppColors.side,
          elevation: 12,
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: height - 16),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(10),
              child: SizedBox(
                width: two ? 420 : 220,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
                        child: Text(_fly,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w800)),
                      ),
                      Wrap(children: [
                        for (final p in pages)
                          SizedBox(
                            width: two ? 210 : 220,
                            child: _MenuTile(
                                label: p,
                                indent: 12,
                                selected: _page == p,
                                onTap: () {
                                  _fly = '';
                                  _go(p);
                                }),
                          ),
                      ]),
                    ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _togglePin() async {
    setState(() {
      _pinned = !_pinned;
      _over = _pinned;
    });
    try {
      (await SharedPreferences.getInstance()).setBool('menuPinned', _pinned);
    } catch (e) {
      debugPrint('Menu pin: $e');
    }
  }

  Widget _menu({bool drawer = false, bool rail = false}) => Material(
        color: AppColors.side,
        child: SafeArea(
          child: ListView(padding: const EdgeInsets.all(10), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 18),
              child: Row(children: [
                const LogoMark(size: 30),
                if (!rail) ...const [
                  SizedBox(width: 10),
                  Expanded(
                      child: Align(
                          alignment: Alignment.centerLeft,
                          child: LogoWord(height: 20, white: true))),
                ],
                if (!rail && !drawer)
                  IconButton(
                      tooltip: _pinned
                          ? 'Unpin: menu opens with the mouse'
                          : 'Pin: keep the menu open',
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      color: Colors.white,
                      onPressed: _togglePin,
                      icon: Icon(_pinned
                          ? Icons.push_pin
                          : Icons.push_pin_outlined)),
              ]),
            ),
            for (final (group, icon, pages) in appMenu)
              if (canOpen(group)) ...[
              Builder(builder: (row) {
                final single = pages.length == 1;
                final tile = _MenuTile(
                  label: group,
                  icon: icon,
                  rail: rail,
                  selected: single
                      ? _page == pages.first
                      : (rail || !drawer) && pages.contains(_page),
                  open: single
                      ? null
                      : drawer
                          ? _open == group
                          : _fly == group,
                  onTap: () {
                    if (single) {
                      _fly = '';
                      _go(pages.first);
                      if (drawer) Navigator.pop(context);
                    } else if (drawer) {
                      setState(() => _open = _open == group ? '' : group);
                    } else {
                      _showFly(group, row);
                    }
                  },
                );
                if (drawer) return tile;
                // On PC the pages open beside the menu as the mouse arrives.
                return MouseRegion(
                  onEnter: (_) {
                    if (!single) return _showFly(group, row);
                    _flyClose?.cancel();
                    setState(() => _fly = '');
                  },
                  onExit: (_) => _leaveFly(),
                  child: tile,
                );
              }),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: drawer && pages.length > 1 && _open == group
                    ? Column(children: [
                        for (final p in pages)
                          _MenuTile(
                              label: p,
                              selected: _page == p,
                              onTap: () {
                                _go(p);
                                Navigator.pop(context);
                              }),
                      ])
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ]),
        ),
      );

  /// The menu group of the open page.
  String get _crumb => appMenu.firstWhere((g) => g.$3.contains(_page)).$1;

  Widget _account() {
    final email = FirebaseAuth.instance.currentUser?.email;
    return PopupMenuButton<String>(
      tooltip: email ?? 'Account',
      onSelected: (v) => _push(switch (v) {
        'team' => const TeamScreen(),
        'account' => const AccountPage(),
        _ => const SettingsScreen(),
      }),
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'account', child: Text('My Account')),
        if (me?.isAdmin == true)
          const PopupMenuItem(value: 'team', child: Text('Team & logins')),
        const PopupMenuItem(value: 'settings', child: Text('Settings')),
      ],
      child: CircleAvatar(
        radius: 18,
        backgroundColor: AppColors.mint,
        child: Text(nameFromEmail(email)[0],
            style: const TextStyle(
                fontWeight: FontWeight.w800, color: AppColors.primaryDark)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Labels holds a web view, which must not be faded or moved.
    final body = _page == 'Labels'
        ? _body()
        : Appear(key: ValueKey(_page), child: _body());

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _search,
      },
      child: Focus(
        autofocus: true,
        child: HelpButton(
            onOpen: _go,
            child: LayoutBuilder(builder: (context, box) {
          if (box.maxWidth < 900) {
            return Scaffold(
              appBar: AppBar(title: Text(_page), actions: [
                IconButton(
                    tooltip: 'Search',
                    onPressed: _search,
                    icon: const Icon(Icons.search)),
                _account(),
                const SizedBox(width: 12),
              ]),
              drawer: Drawer(
                  child: StatefulBuilder(builder: (context, redraw) {
                return NotificationListener<_Redraw>(
                  onNotification: (_) {
                    redraw(() {});
                    return true;
                  },
                  child: _menu(drawer: true),
                );
              })),
              body: body,
            );
          }
          // Unpinned keeps only the icons; the mouse opens the menu over the
          // page, without moving the page.
          final side = _pinned ? 232.0 : 68.0;
          final wide = _pinned || _over || _fly.isNotEmpty;
          final width = !wide ? 68.0 : (_pinned ? 232.0 : 248.0);
          return Scaffold(
            body: Stack(children: [
              Positioned(
                left: side,
                top: 0,
                right: 0,
                bottom: 0,
                child: Column(children: [
                  Container(
                    decoration: const BoxDecoration(
                        color: Colors.white,
                        border: Border(
                            bottom: BorderSide(color: AppColors.border))),
                    constraints: const BoxConstraints(minHeight: 56),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                    child: Row(children: [
                      Expanded(
                        child: Text.rich(TextSpan(children: [
                          if (_crumb != _page)
                            TextSpan(
                                text: '$_crumb  /  ',
                                style: const TextStyle(
                                    color: AppColors.muted,
                                    fontWeight: FontWeight.w500)),
                          TextSpan(text: _page),
                        ], style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text))),
                      ),
                      OutlinedButton.icon(
                        onPressed: _search,
                        icon: const Icon(Icons.search, size: 18),
                        label: const Text('Search orders  ·  Ctrl K'),
                      ),
                      const SizedBox(width: 14),
                      _account(),
                    ]),
                  ),
                  Expanded(child: body),
                ]),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: MouseRegion(
                  onEnter: (_) => setState(() => _over = true),
                  onExit: (_) => setState(() => _over = false),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    width: width,
                    clipBehavior: Clip.hardEdge,
                    decoration: const BoxDecoration(color: AppColors.side),
                    child: _menu(rail: !wide),
                  ),
                ),
              ),
              if (_fly.isNotEmpty)
                _flyout(width, box.maxHeight),
            ]),
          );
        })),
      ),
    );
  }
}

class _Redraw extends Notification {}

class _MenuTile extends StatelessWidget {
  const _MenuTile(
      {required this.label,
      required this.selected,
      required this.onTap,
      this.icon,
      this.open,
      this.rail = false,
      this.indent = 38});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool? open;

  /// Icon only.
  final bool rail;

  /// Space before a label that has no icon.
  final double indent;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : const Color(0xFFD6D7F0);
    final tile = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
            color: selected
                ? const Color(0xFF4338CA)
                : open == true
                    ? const Color(0x12FFFFFF)
                    : const Color(0x004338CA),
            borderRadius: BorderRadius.circular(9)),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            hoverColor: const Color(0x14FFFFFF),
            onTap: () {
              onTap();
              // Lets an open drawer show the group that was just opened.
              _Redraw().dispatch(context);
            },
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  icon == null ? indent : (rail ? 14 : 10), 9, rail ? 0 : 8, 9),
              child: Row(children: [
                if (icon != null)
                  Icon(icon,
                      size: 19,
                      color: selected ? Colors.white : const Color(0xFF9A9CC4)),
                if (!rail) ...[
                  if (icon != null) const SizedBox(width: 10),
                  Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                            color: fg)),
                  ),
                  if (open != null)
                    AnimatedRotation(
                      turns: open! ? 0.25 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(Icons.chevron_right,
                          size: 16, color: Color(0xFF9A9CC4)),
                    ),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
    return rail ? Tooltip(message: label, child: tile) : tile;
  }
}
