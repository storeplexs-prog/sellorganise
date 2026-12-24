import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data.dart';
import '../ui.dart';
import '../widgets.dart';
import 'dashboard_screen.dart';
import 'ims/ims_screen.dart';
import 'labels_screen.dart';
import 'orders_screen.dart';
import 'panels_screen.dart';
import '../update_check.dart';
import 'pnl_screen.dart';
import 'search.dart';
import 'settings_screen.dart';
import 'tasks_screen.dart';
import 'team_screen.dart';
import '../team.dart';
import '../auto.dart';

class _Page {
  const _Page(this.label, this.subtitle, this.icon, this.iconOn);
  final String label;
  final String subtitle;
  final IconData icon;
  final IconData iconOn;
}

const _pages = [
  _Page('Today', 'Your business at a glance', Icons.wb_sunny_outlined,
      Icons.wb_sunny_rounded),
  _Page('Plan', 'Daily and dated work for every account',
      Icons.event_note_outlined, Icons.event_note_rounded),
  _Page('Money', 'Sales, costs and profit by account',
      Icons.account_balance_wallet_outlined,
      Icons.account_balance_wallet_rounded),
  _Page('Orders', 'Orders, returns and RTO across channels',
      Icons.local_shipping_outlined, Icons.local_shipping_rounded),
  _Page('Panels', 'Log in to each seller panel, press Done, get the numbers',
      Icons.hub_outlined, Icons.hub_rounded),
  _Page('Labels', 'Sort Meesho labels by courier and SKU, ready to print',
      Icons.sell_outlined, Icons.sell_rounded),
  _Page('IMS', 'Inventory, master SKUs, channel SKU links and stock updates',
      Icons.warehouse_outlined, Icons.warehouse_rounded),
];

/// Order in the menus (page numbers above stay fixed; other files use them).
const _menuOrder = [0, 1, 2, 6, 3, 4, 5];

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  final _auto = AutoStock();

  @override
  void dispose() {
    _auto.stop();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    seedIfEmpty().then((_) {
      if (mounted) _auto.start();
    }).catchError((Object e) {
      debugPrint('Seed failed: $e');
    });
    WidgetsBinding.instance
        .addPostFrameCallback((_) => checkForUpdate(context));
  }

  void _go(int i) => setState(() => _index = i);

  void _search() => openGlobalSearch(context, _go);

  void _settings() => Navigator.push(
      context, MaterialPageRoute(builder: (_) => const SettingsScreen()));

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      DashboardScreen(onOpen: _go),
      const TasksScreen(),
      const PnlScreen(),
      const OrdersScreen(),
      const PanelsScreen(),
      const LabelsScreen(),
      const ImsScreen(),
    ];
    // Panels and Labels hold web views, which must not be faded or moved.
    final body = _index == 4 || _index == 5
        ? pages[_index]
        : Appear(key: ValueKey(_index), child: pages[_index]);
    final page = _pages[_index];

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _search,
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 900;
          if (!wide) {
            return Scaffold(
              appBar: AppBar(
                titleSpacing: 16,
                title: Row(children: [
                  const LogoMark(size: 30),
                  const SizedBox(width: 10),
                  Text(page.label),
                ]),
                actions: [
                  IconButton(
                      tooltip: 'Search',
                      onPressed: _search,
                      icon: const Icon(Icons.search)),
                  _NewMenu(onDone: _go),
                  IconButton(
                      tooltip: 'Settings',
                      onPressed: _settings,
                      icon: const Icon(Icons.tune)),
                ],
              ),
              body: body,
              bottomNavigationBar: _Badges(
                builder: (badges) => NavigationBar(
                  selectedIndex: _menuOrder.indexOf(_index),
                  onDestinationSelected: (i) => _go(_menuOrder[i]),
                  labelBehavior:
                      NavigationDestinationLabelBehavior.onlyShowSelected,
                  destinations: [
                    for (final i in _menuOrder)
                      NavigationDestination(
                        icon: Badge(
                          isLabelVisible: (badges[i] ?? 0) > 0,
                          label: Text('${badges[i] ?? 0}'),
                          child: Icon(_pages[i].icon),
                        ),
                        selectedIcon: Icon(_pages[i].iconOn),
                        label: _pages[i].label,
                      ),
                  ],
                ),
              ),
            );
          }

          return Scaffold(
            body: Row(children: [
              _Rail(
                  index: _index,
                  onSelect: _go,
                  onSettings: _settings),
              Expanded(
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 22, 24, 8),
                    child: Row(children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(page.label,
                                style: const TextStyle(
                                    letterSpacing: -0.6,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.text)),
                            Container(
                              width: 34,
                              height: 3,
                              margin: const EdgeInsets.only(top: 2, bottom: 6),
                              decoration: BoxDecoration(
                                  gradient: AppColors.brand,
                                  borderRadius: BorderRadius.circular(2)),
                            ),
                            Text(page.subtitle,
                                style: const TextStyle(color: AppColors.muted)),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _search,
                        icon: const Icon(Icons.search, size: 18),
                        label: const Text('Search  ·  Ctrl K'),
                      ),
                      const SizedBox(width: 10),
                      _NewMenu(onDone: _go, big: true),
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

/// Live counts shown as badges: 1 = tasks due/overdue, 3 = orders to dispatch.
class _Badges extends StatelessWidget {
  const _Badges({required this.builder});
  final Widget Function(Map<int, int> badges) builder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: col('tasks').snapshots(),
      builder: (context, ts) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: col('orders').snapshots(),
        builder: (context, os) {
          final t0 = today();
          var due = 0;
          for (final d in ts.data?.docs ?? <Doc>[]) {
            final t = d.data();
            final date = s(t['date']);
            final isDue = t['daily'] == true ||
                (date.isNotEmpty && date.compareTo(t0) <= 0);
            if (isDue && !taskDone(t, t0)) due++;
          }
          var dispatch = 0;
          for (final d in os.data?.docs ?? <Doc>[]) {
            final st = s(d.data()['status']);
            if (st == 'Pending' || st == 'Ready to ship') dispatch++;
          }
          return builder({1: due, 3: dispatch});
        },
      ),
    );
  }
}

/// Floating white side menu for PC.
class _Rail extends StatelessWidget {
  const _Rail(
      {required this.index, required this.onSelect, required this.onSettings});
  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final email = FirebaseAuth.instance.currentUser?.email;
    return Container(
      width: 104,
      margin: const EdgeInsets.fromLTRB(14, 14, 0, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
      ),
      child: _Badges(
        builder: (badges) => Column(children: [
          const SizedBox(height: 18),
          const LogoMark(size: 42),
          const SizedBox(height: 22),
          Expanded(
            child: SingleChildScrollView(
              child: Column(children: [
                for (final i in _menuOrder)
                  _RailItem(
                    page: _pages[i],
                    selected: i == index,
                    badge: badges[i] ?? 0,
                    onTap: () => onSelect(i),
                  ),
              ]),
            ),
          ),
          if (me?.isAdmin == true)
            IconButton(
              tooltip: 'Team & logins',
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const TeamScreen())),
              icon: const Icon(Icons.admin_panel_settings_outlined,
                  color: AppColors.muted),
            ),
          IconButton(
            tooltip: 'Settings',
            onPressed: onSettings,
            icon: const Icon(Icons.tune, color: AppColors.muted),
          ),
          const SizedBox(height: 6),
          Tooltip(
            message: email ?? '',
            child: CircleAvatar(
              radius: 18,
              backgroundColor: AppColors.mint,
              child: Text(nameFromEmail(email)[0],
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primaryDark)),
            ),
          ),
          const SizedBox(height: 18),
        ]),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem(
      {required this.page,
      required this.selected,
      required this.badge,
      required this.onTap});
  final _Page page;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            gradient: selected ? AppColors.brand : null,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(children: [
            Badge(
              isLabelVisible: badge > 0,
              label: Text('$badge'),
              backgroundColor: AppColors.red,
              child: AnimatedScale(
                  scale: selected ? 1.18 : 1,
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  child: Icon(selected ? page.iconOn : page.icon,
                      color: selected ? Colors.white : AppColors.muted)),
            ),
            const SizedBox(height: 4),
            Text(page.label,
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : AppColors.muted)),
          ]),
        ),
      ),
    );
  }
}

/// "+ New" menu: add a task, order or sales entry from anywhere.
class _NewMenu extends StatelessWidget {
  const _NewMenu({required this.onDone, this.big = false});
  final ValueChanged<int> onDone;
  final bool big;

  @override
  Widget build(BuildContext context) {
    return AccountsBuilder(builder: (context, accounts) {
      Future<void> pick(String v) async {
        switch (v) {
          case 'task':
            await addOrEditTask(context, accounts);
            onDone(1);
          case 'order':
            await addOrEditOrder(context, accounts);
            onDone(3);
          case 'sale':
            await addOrEditPnl(context, accounts);
            onDone(2);
        }
      }

      final items = <PopupMenuEntry<String>>[
        const PopupMenuItem(
            value: 'task',
            child: ListTile(
                leading: Icon(Icons.event_note_outlined), title: Text('Task'))),
        const PopupMenuItem(
            value: 'order',
            child: ListTile(
                leading: Icon(Icons.local_shipping_outlined),
                title: Text('Order'))),
        const PopupMenuItem(
            value: 'sale',
            child: ListTile(
                leading: Icon(Icons.account_balance_wallet_outlined),
                title: Text('Sales entry'))),
      ];
      if (!big) {
        return PopupMenuButton<String>(
          tooltip: 'New',
          icon: const Icon(Icons.add_circle_outline),
          onSelected: pick,
          itemBuilder: (_) => items,
        );
      }
      return PopupMenuButton<String>(
        tooltip: 'New',
        onSelected: pick,
        itemBuilder: (_) => items,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          decoration: BoxDecoration(
            gradient: AppColors.brand,
            borderRadius: BorderRadius.circular(14),
            boxShadow: AppColors.softShadow,
          ),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.add, color: Colors.white, size: 18),
            SizedBox(width: 6),
            Text('New',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w800)),
          ]),
        ),
      );
    });
  }
}
