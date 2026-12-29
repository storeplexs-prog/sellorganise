import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/usb_print.dart';

void main() {
  // 9 dots wide: black, white x7, black.
  final rgba = Uint8List.fromList([
    for (var x = 0; x < 9; x++)
      ...(x == 0 || x == 8 ? [0, 0, 0, 255] : [255, 255, 255, 255])
  ]);

  test('a page becomes one bit for each dot', () {
    final (dots, row) = toDots(rgba, 9, 1);
    expect(row, 2);
    expect(dots, [0x80, 0x80]);
    expect(toDots(Uint8List(4), 1, 1).$1, [0]); // see-through is white
  });

  test('a wide label is turned to fill a tall roll', () {
    final (turned, w, h) = turnPage(rgba, 9, 1);
    expect((w, h), (1, 9));
    expect(toDots(turned, w, h).$1, [0x80, 0, 0, 0, 0, 0, 0, 0, 0x80]);
    expect(needsTurn(1000, 600, PrintSettings()), true);
    expect(needsTurn(600, 1000, PrintSettings()), false);
    expect(needsTurn(400, 200, PrintSettings(widthMm: 50, heightMm: 25)), false);
  });

  test('each printer language gets its own bytes', () {
    final (dots, row) = toDots(rgba, 9, 1);
    final tspl = latin1.decode(printJob('tspl', dots, row, 1));
    expect(tspl, contains('BITMAP 0,0,2,1,0,\x7F\x7F\r\nPRINT 1,1'));
    expect(latin1.decode(printJob('zpl', dots, row, 1)),
        contains('^GFA,2,2,2,8080^FS^PQ1^XZ'));
    expect(printJob('escpos', dots, row, 1),
        [0x1D, 0x76, 0x30, 0, 2, 0, 1, 0, 0x80, 0x80, 0x1B, 0x64, 3]);
  });

  test('the printer tells which language to try first', () {
    expect(guessLanguage('MFG:X;CMD:ZPL;', 'X', 1), 'zpl');
    expect(guessLanguage('', 'POS-58', 1), 'escpos');
    expect(guessLanguage('', 'Label Printer', 1), 'tspl');
  });

  test('settings go to the printer', () {
    final (dots, row) = toDots(rgba, 9, 1);
    final set = PrintSettings(
        widthMm: 100, heightMm: 150, density: 10, speed: 3, copies: 2);
    final tspl = latin1.decode(printJob('tspl', dots, row, 1, set));
    expect(tspl, contains('SIZE 100 mm,150 mm'));
    expect(tspl, contains('DENSITY 10\r\nSPEED 3'));
    expect(tspl, contains('PRINT 1,2'));
    expect(PrintSettings.fromMap(set.toMap()).toMap(), set.toMap());
    final (test, testRow, h) = testPattern(set);
    expect(test.length, testRow * h);
  });

  test('white edges are cut off and the print fills the label', () {
    // A 6 x 4 white page with a 2 x 1 black mark.
    final page = Uint8List(6 * 4 * 4)..fillRange(0, 96, 255);
    for (final x in [2, 3]) {
      page.setRange((6 + x) * 4, (6 + x) * 4 + 3, [0, 0, 0]);
    }
    final box = inkBox(page, 6, 4)!;
    expect(box, (2, 1, 2, 1));
    expect(toDots(cutPage(page, 6, box, 2, 1), 2, 1).$1, [0xC0]);
    expect(inkBox(Uint8List(16)..fillRange(0, 16, 255), 2, 2), null);
    expect(fitScale(400, 200, 800, 1200), 2);
    expect(fitScale(10, 10, 800, 1200), 4);
  });
}
