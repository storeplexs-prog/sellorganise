import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/photo.dart';
import 'package:sellorganise/screens/help.dart';
import 'package:sellorganise/ui.dart';

void main() {
  testWidgets('help answers and offers to open the page', (t) async {
    String? opened;
    await t.pumpWidget(MaterialApp(
        theme: appTheme(),
        home: Scaffold(
            body: HelpButton(
                onOpen: (p) => opened = p, child: const SkuPhoto('not-a-photo')))));
    expect(t.takeException(), isNull);
    await t.tap(find.text('Help'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sort my labels'));
    await t.pumpAndSettle();
    await t.tap(find.text('Open Labels'));
    await t.pumpAndSettle();
    expect(opened, 'Labels');

    await t.tap(find.text('Help'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'qwerty');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Request a callback'), findsOneWidget);
  });
}
