import 'package:flutter/material.dart';

import '../data.dart';
import 'dashboard_screen.dart';
import 'orders_screen.dart';
import 'pnl_screen.dart';
import 'products_screen.dart';
import 'settings_screen.dart';
import 'tasks_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _labels = ['Home', 'Tasks', 'Sales & P&L', 'Products', 'Orders'];
  static const _icons = [
    Icons.dashboard_outlined,
    Icons.checklist,
    Icons.currency_rupee,
    Icons.inventory_2_outlined,
    Icons.local_shipping_outlined,
  ];

  @override
  void initState() {
    super.initState();
    seedIfEmpty().catchError((Object e) {
      debugPrint('Seed failed: $e');
    });
  }

  void _go(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      DashboardScreen(onOpen: _go),
      const TasksScreen(),
      const PnlScreen(),
      const ProductsScreen(),
      const OrdersScreen(),
    ];
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 800;
      return Scaffold(
        appBar: AppBar(
          title: Text('SellOrganise · ${_labels[_index]}'),
          actions: [
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const SettingsScreen())),
            ),
          ],
        ),
        body: wide
            ? Row(children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: _go,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (var i = 0; i < _labels.length; i++)
                      NavigationRailDestination(
                          icon: Icon(_icons[i]), label: Text(_labels[i])),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: pages[_index]),
              ])
            : pages[_index],
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: _index,
                onDestinationSelected: _go,
                destinations: [
                  for (var i = 0; i < _labels.length; i++)
                    NavigationDestination(
                        icon: Icon(_icons[i]), label: _labels[i]),
                ],
              ),
      );
    });
  }
}
