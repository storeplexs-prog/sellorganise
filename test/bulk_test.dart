import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/data.dart' as data;
import 'package:sellorganise/screens/orders_screen.dart';
import 'package:sellorganise/screens/pnl_screen.dart';
import 'package:sellorganise/screens/products_screen.dart';
import 'package:sellorganise/screens/tasks_screen.dart';
import 'package:sellorganise/ui.dart';

/// Bulk select on the main pages: select all, then delete.
void main() {
  for (final (size, name) in [
    (const Size(1300, 760), 'pc'),
    (const Size(390, 800), 'phone'),
  ]) {
    for (final (coll, screen) in <(String, Widget)>[
      ('orders', const OrdersScreen()),
      ('products', const ProductsScreen()),
      ('pnl', const PnlScreen()),
      ('tasks', const TasksScreen()),
    ]) {
      testWidgets('bulk delete $coll on $name', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        data.db = FakeFirebaseFirestore();
        for (var i = 0; i < 2; i++) {
          await data.db.collection(coll).add({
            'orderId': 'O$i', 'sku': 'S$i', 'title': 'T$i', 'daily': true,
            'date': '2026-12-24', 'createdAt': DateTime(2026, 12, 24),
          });
        }
        await t.pumpWidget(
            MaterialApp(theme: appTheme(), home: Scaffold(body: screen)));
        await t.pumpAndSettle();
        if (coll == 'tasks') {
          await t.tap(find.text('Select'));
          await t.pumpAndSettle();
        }
        final all = find.text('Select all (2)');
        await t.ensureVisible(all);
        await t.pumpAndSettle();
        await t.tap(find.byWidgetPredicate((w) => w is Checkbox && w.tristate));
        await t.pumpAndSettle();
        expect(find.text('2 selected'), findsOneWidget);
        await t.ensureVisible(find.text('Delete'));
        await t.pumpAndSettle();
        await t.tap(find.text('Delete'));
        await t.pumpAndSettle();
        await t.tap(find.text('Yes'));
        await t.pumpAndSettle();
        expect((await data.db.collection(coll).get()).docs, isEmpty);
      });
    }
  }
}
