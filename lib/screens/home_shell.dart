import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../auto.dart';
import '../data.dart';
import '../otp.dart';
import '../processor.dart';
import '../team.dart';
import '../ui.dart';
import '../update_check.dart';
import 'api_screen.dart';
import 'batch_page.dart';
import 'dashboard_screen.dart';
import 'dispatch_page.dart';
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
import 'team_screen.dart';
import '../team.dart' show canSee, seesOrders;

/// The menu: groups and their pages.
const appMenu = <(String, IconData, List<String>)>[
  ('Dashboard', Icons.space_dashboard_outlined, ['Dashboard']),
  ('Orders', Icons.shopping_bag_outlined, [
    'Shipments', 'Auto Processor', 'All Orders', 'Picklists', 'Manifests', 'Scan & Pack',
    'Pack Verification', 'Dispatch Verification', 'Labels',
    'Saved Labels',
  ]),
  ('Returns', Icons.assignment_return_outlined, ['Channel Returns', 'Putaway']),
  ('Inventory', Icons.warehouse_outlined, [
    'Inventory', 'Update Inventory', 'Inventory Adjustment Logs',
    'Shelf Mapping', 'Bins', 'Low Stock', 'Kit Production',
  ]),
  ('Products', Icons.sell_outlined,
      ['Products', 'Bundles', 'Link Channel SKUs', 'Product Category']),
  ('Upload', Icons.upload_outlined, ['Panel Reports', 'Stock Files', ...uploadKinds]),
  ('Reports', Icons.insert_chart_outlined,
      ['Order Reports', 'Reports Dashboard']),
  ('Channels', Icons.hub_outlined, ['Channels']),
];

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  String _page = 'Dashboard';
  String _open = 'Dashboard';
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
        me?.isAdmin != true ||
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
    _stopUpdates?.call();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _sync = Timer.periodic(
        const Duration(seconds: 30), (_) => _checkChannels());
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

  void _go(String page) => setState(() {
        _page = page;
        _open = appMenu.firstWhere((g) => g.$3.contains(page)).$1;
      });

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
        'Labels' => const LabelsScreen(),
        'Saved Labels' => const SavedLabelsPage(),
        'Channel Returns' => const ReturnsPage(),
        'Putaway' => const PutawayPage(),
        'Order Reports' => const OrderReportsPage(),
        'Channels' => me?.isAdmin == true
            ? const ApiScreen(embedded: true)
            : const Center(child: Text('Only admins can manage channels.')),
        _ => ImsScreen(page: _page, onPage: _go),
      };

  Widget _menu({bool drawer = false}) => Material(
        color: Colors.white,
        child: SafeArea(
          child: ListView(padding: const EdgeInsets.all(10), children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(6, 6, 6, 18),
              child: Row(children: [
                LogoMark(size: 28),
                SizedBox(width: 10),
                Text('SellOrganise',
                    style: TextStyle(
                        color: AppColors.text,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800)),
              ]),
            ),
            for (final (group, icon, pages) in appMenu)
              if (canSee(group)) ...[
              _MenuTile(
                label: group,
                icon: icon,
                selected: pages.length == 1 && _page == pages.first,
                open: pages.length == 1 ? null : _open == group,
                onTap: () {
                  if (pages.length == 1) {
                    _go(pages.first);
                    if (drawer) Navigator.pop(context);
                  } else {
                    setState(() => _open = _open == group ? '' : group);
                  }
                },
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: pages.length > 1 && _open == group
                    ? Column(children: [
                        for (final p in pages)
                          _MenuTile(
                              label: p,
                              selected: _page == p,
                              onTap: () {
                                _go(p);
                                if (drawer) Navigator.pop(context);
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
      onSelected: (v) => _push(
          v == 'team' ? const TeamScreen() : const SettingsScreen()),
      itemBuilder: (_) => [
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
          return Scaffold(
            body: Row(children: [
              Container(
                width: 224,
                decoration: const BoxDecoration(
                    border:
                        Border(right: BorderSide(color: AppColors.border))),
                child: _menu(),
              ),
              Expanded(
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
            ]),
          );
        }),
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
      this.open});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool? open;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.primary : const Color(0xFF475467);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
            color: selected
                ? AppColors.mint
                : AppColors.mint.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(6)),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () {
            onTap();
            // Lets an open drawer show the group that was just opened.
            _Redraw().dispatch(context);
          },
          child: Padding(
            padding:
                EdgeInsets.fromLTRB(icon == null ? 29 : 1, 7, 10, 7),
            child: Row(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutBack,
                width: 3,
                height: selected ? 16 : 0,
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(2)),
              ),
              if (icon != null) ...[
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: fg)),
              ),
              if (open != null)
                Icon(open! ? Icons.expand_less : Icons.expand_more,
                    size: 16, color: AppColors.muted),
            ]),
          ),
        ),
        ),
      ),
    );
  }
}
