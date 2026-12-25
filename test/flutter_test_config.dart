import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads the app font, so page tests measure text as the real app does.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final family in ['Geist', 'Jakarta']) {
    final font = FontLoader(family);
    for (final w in [400, 500, 600, 700, 800]) {
      final bytes = File('assets/fonts/$family-$w.ttf').readAsBytesSync();
      font.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await font.load();
  }
  await testMain();
}
