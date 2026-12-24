import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/data.dart' as data;
import 'package:sellorganise/screens/ims/ims_screen.dart';
import 'package:sellorganise/ui.dart';

import 'sample_data.dart';

/// Opens every IMS page on PC and phone sizes with sample data. A page that
/// breaks or overflows fails the test. Pictures go to test/shots.
Future<void> loadFonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  for (final (family, files) in [
    ('Roboto', ['Roboto-Regular.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf']),
    ('MaterialIcons', ['MaterialIcons-Regular.otf']),
  ]) {
    final l = FontLoader(family);
    for (final f in files) {
      final file = File('$dir/$f');
      if (file.existsSync()) {
        l.addFont(Future.value(ByteData.view(file.readAsBytesSync().buffer)));
      }
    }
    await l.load();
  }
}

void main() {
  setUpAll(loadFonts);

  for (final (size, name) in [
    (const Size(1300, 760), 'pc'),
    (const Size(390, 800), 'phone'),
  ]) {
    testWidgets('all IMS pages on $name', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      data.db = FakeFirebaseFirestore();
      await data.seedIfEmpty();
      await seedSample();
      final db = data.db;
      await db.collection('masterSkus').doc('MS-LOCK1').update({
        'cost': 10,
        'category': 'Locks',
        'inv': {
          'Main': {'good': 120, 'bad': 4},
          'A-1': {'good': 30, 'bad': 0},
        },
      });
      await db.collection('masterSkus').doc('MS-LIGHT-MC').update({
        'inv': {
          'Main': {'good': 3, 'bad': 0}
        },
      });
      await db.collection('categories').doc('Locks').set({'name': 'Locks', 'gst': 18});
      await db.collection('kitJobs').doc('KIT-1').set({
        'code': 'MS-C1-M', 'qty': 2, 'status': 'Open', 'by': 'Test',
        'createdAt': DateTime(2026, 12, 24),
      });
      await db.collection('stockMoves').add({
        'code': 'MS-LOCK1', 'shelf': 'Main', 'good': true, 'qty': 120,
        'stock': 120, 'type': 'Add', 'note': 'First stock', 'source': 'Manual',
        'by': 'Test', 'at': DateTime(2026, 12, 24, 10),
      });

      await t.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(),
          home: const Scaffold(body: ImsScreen())));
      await t.pumpAndSettle();

      for (final (group, _, pages) in imsMenu) {
        for (final p in pages) {
          if (name == 'pc') {
            if (find.text(p).evaluate().isEmpty || p == group) {
              if (!(p == 'Inventory')) {
                await t.tap(find.text(group).first);
                await t.pumpAndSettle();
              }
            }
            await t.tap(p == group ? find.text(p).at(1) : find.text(p).first);
          } else {
            await t.tap(find.byIcon(Icons.menu));
            await t.pumpAndSettle();
            final tile = find.descendant(
                of: find.byType(BottomSheet),
                matching: find.widgetWithText(ListTile, p));
            await t.scrollUntilVisible(tile, 80,
                scrollable: find.descendant(
                    of: find.byType(BottomSheet),
                    matching: find.byType(Scrollable)));
            await t.pumpAndSettle();
            await t.tap(tile);
          }
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: '$p on $name');
          await expectLater(find.byType(MaterialApp),
              matchesGoldenFile('shots/${name}_${p.replaceAll(RegExp('[^A-Za-z]+'), '_')}.png'));
        }
      }
    });
  }

  testWidgets('adding stock by hand saves stock and log', (t) async {
    t.view.physicalSize = const Size(1300, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    data.db = FakeFirebaseFirestore();
    await data.seedIfEmpty();
      await seedSample();
    await t.pumpWidget(MaterialApp(
        theme: appTheme(), home: const Scaffold(body: ImsScreen())));
    await t.pumpAndSettle();
    if (find.text('Update Inventory').evaluate().isEmpty) {
      await t.tap(find.text('Inventory').first);
      await t.pumpAndSettle();
    }
    await t.tap(find.text('Update Inventory'));
    await t.pumpAndSettle();
    await t.tap(find.text('Master SKU *'));
    await t.pumpAndSettle();
    // The list is long: search in it first.
    await t.enterText(find.widgetWithText(TextField, 'Search'), 'lock1');
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ListTile, 'MS-LOCK1'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Quantity *'), '25');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final m = await data.db.collection('masterSkus').doc('MS-LOCK1').get();
    expect(m.data()!['inv']['Main']['good'], 25);
    expect(m.data()!['name'], 'Cycle Lock (Single)');
    final log = await data.db.collection('stockMoves').get();
    expect(log.docs.single.data()['qty'], 25);
  });
}
