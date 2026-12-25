import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/data.dart' as data;
import 'package:sellorganise/screens/mobile/phone_tools.dart';
import 'package:sellorganise/ui.dart';

import 'ims_ui_test.dart' show loadFonts;
import 'sample_data.dart';

/// Every phone tool must open on a small phone without breaking.
void main() {
  setUpAll(loadFonts);

  for (final (_, tools) in phoneTools) {
    for (final (name, _, _) in tools) {
      testWidgets('phone tool $name', (t) async {
        t.view.physicalSize = const Size(360, 740);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        data.db = FakeFirebaseFirestore();
        await data.seedIfEmpty();
        await seedSample();
        await t.pumpWidget(MaterialApp(
            theme: appTheme(),
            home: Scaffold(
                body: Builder(builder: (c) => phonePage(c, name)))));
        for (var i = 0; i < 10; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 5));
      });
    }
  }

  testWidgets('tool tiles fit a small phone', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: appTheme(),
        home: Scaffold(
            body: ListView(children: [
          for (final (group, tools) in phoneTools)
            AppCard(
                title: group,
                child: ToolGrid([for (final x in tools) x.$1])),
        ]))));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
