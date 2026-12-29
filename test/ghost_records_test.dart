import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Half copies an old fault left in the orders must never be listed or counted.
/// A screen that lists orders by stage has to drop them (QueryList does).
void main() {
  test('every list of orders by stage leaves out the half copies', () {
    final missed = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          if (f.readAsStringSync() case final text
              when RegExp(r"col\('orders'\)\s*\.where\('(status|batchAt|labelAt)'")
                      .hasMatch(text) &&
                  !text.contains('isGhost(') &&
                  !text.contains('QueryList('))
            f.path
    ];
    expect(missed, isEmpty);
  });
}
