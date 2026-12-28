import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The command languages tried, in this order.
const printerLanguages = {
  'tspl': 'Label printer (TSPL)',
  'zpl': 'Label printer (ZPL, Zebra)',
  'escpos': 'Receipt printer (ESC/POS)',
};

/// The most dots across one line that each kind of printer has.
const _dots = {'tspl': 832, 'zpl': 832, 'escpos': 576};

/// The language to try first, from what the printer says about itself.
String guessLanguage(String info, String name, int vendor) {
  final t = '$info $name'.toUpperCase();
  if (t.contains('TSPL') || t.contains('TSC')) return 'tspl';
  if (t.contains('ZPL') || t.contains('ZEBRA') || vendor == 0x0A5F) {
    return 'zpl';
  }
  if (t.contains('ESC/POS') || t.contains('RECEIPT') || t.contains('POS-')) {
    return 'escpos';
  }
  return 'tspl';
}

/// A page as one bit per dot, rows padded to whole bytes. 1 = black.
(Uint8List, int) toDots(Uint8List rgba, int width, int height) {
  final row = (width + 7) >> 3;
  final out = Uint8List(row * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      final a = rgba[i + 3];
      // See-through is white paper.
      final grey =
          (rgba[i] * 3 + rgba[i + 1] * 6 + rgba[i + 2]) * a ~/ 2550 + 255 - a;
      if (grey < 160) out[y * row + (x >> 3)] |= 0x80 >> (x & 7);
    }
  }
  return (out, row);
}

/// One page as the bytes the printer takes.
Uint8List printJob(String language, Uint8List dots, int row, int height) {
  final out = BytesBuilder();
  void text(String v) => out.add(ascii.encode(v));
  switch (language) {
    case 'zpl':
      final hex = StringBuffer();
      for (final b in dots) {
        hex.write(b.toRadixString(16).padLeft(2, '0'));
      }
      text('^XA^PW${row * 8}^LL$height^FO0,0'
          '^GFA,${dots.length},${dots.length},$row,$hex^FS^XZ');
    case 'escpos':
      // In bands: small printers cannot hold a whole page.
      for (var y = 0; y < height; y += 256) {
        final h = min(256, height - y);
        out.add([0x1D, 0x76, 0x30, 0, row & 255, row >> 8, h & 255, h >> 8]);
        out.add(Uint8List.sublistView(dots, y * row, (y + h) * row));
      }
      out.add([0x1B, 0x64, 3]);
    default:
      String mm(int px) => (px * 25.4 / 203).round().toString();
      text('SIZE ${mm(row * 8)} mm,${mm(height)} mm\r\n'
          'GAP 2 mm,0 mm\r\nDIRECTION 1\r\nCLS\r\n'
          'BITMAP 0,0,$row,$height,0,');
      // TSPL prints the 0 bits.
      out.add(Uint8List.fromList([for (final b in dots) b ^ 0xFF]));
      text('\r\nPRINT 1,1\r\n');
  }
  return out.toBytes();
}

const _usb = MethodChannel('sellorganise/usb');

Future<List<(Uint8List, int, int)>> _pages(Uint8List pdf, int most) async {
  Future<List<PdfRaster>> at(double dpi) =>
      Printing.raster(pdf, dpi: dpi).toList();
  var pages = await at(203);
  final wide = pages.fold<int>(0, (m, p) => max(m, p.width));
  // A page wider than the printer is made smaller, not cut.
  if (wide > most) pages = await at(203 * most / wide);
  return [
    for (final p in pages)
      () {
        final (dots, row) = toDots(p.pixels, p.width, p.height);
        return (dots, row, p.height);
      }()
  ];
}

Future<bool> _ask(
    BuildContext context, String title, String text, String yes) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No')),
        FilledButton(
            onPressed: () => Navigator.pop(context, true), child: Text(yes)),
      ],
    ),
  );
  return ok == true;
}

/// Prints the PDF on the printer plugged into the phone. The first time it
/// prints one test page and asks, then remembers what worked.
Future<void> usbPrint(BuildContext context, Uint8List pdf) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));
  try {
    final found = await _usb.invokeListMethod<Map<Object?, Object?>>('printers');
    if (found == null || found.isEmpty) {
      return say('No printer found. Plug it into the phone with a USB (OTG) '
          'cable, switch it on and try again.');
    }
    final printer = found.first;
    final id = '${printer['id']}', name = '${printer['name']}';
    final vendor = printer['vendor'] as int;
    final allowed =
        await _usb.invokeMethod<bool>('permission', {'id': id}) ?? false;
    if (!allowed) return say('Printing needs your OK for the printer.');

    Future<void> send((Uint8List, int, int) page, String language) =>
        _usb.invokeMethod('send', {
          'id': id,
          'data': printJob(language, page.$1, page.$2, page.$3),
        });

    final prefs = await SharedPreferences.getInstance();
    final key = 'usbPrinter_${vendor}_${printer['product']}';
    final known = prefs.getString(key);
    var language = known ?? '';
    var first = 0;
    say('Printing on $name...');
    if (!printerLanguages.containsKey(language)) {
      final info = await _usb.invokeMethod<String>('info', {'id': id}) ?? '';
      final best = guessLanguage(info, name, vendor);
      language = '';
      for (final l in [
        best,
        ...printerLanguages.keys.where((l) => l != best)
      ]) {
        final pages = await _pages(pdf, _dots[l]!);
        if (pages.isEmpty || !context.mounted) return;
        await send(pages.first, l);
        if (!context.mounted) return;
        if (await _ask(context, 'Did the first page print correctly?',
            '${printerLanguages[l]} was tried on $name.', 'Yes')) {
          language = l;
          break;
        }
        if (!context.mounted) return;
        if (!await _ask(context, 'Try another way?',
            'SellOrganise can try another printer language.', 'Try')) {
          return;
        }
      }
      if (language.isEmpty) {
        return say('This printer did not work. Use Open PDF to print it.');
      }
      await prefs.setString(key, language);
      first = 1; // The test page was the first label.
    }
    final pages = await _pages(pdf, _dots[language]!);
    for (final page in pages.skip(first)) {
      await send(page, language);
    }
    say('Sent ${pages.length} ${pages.length == 1 ? 'page' : 'pages'} to $name');
  } on PlatformException catch (e) {
    say(e.message ?? 'Printing failed.');
  } catch (e) {
    say('Printing failed: $e');
  }
}

/// Forgets what was learned about printers, to test them again.
Future<void> forgetPrinters() async {
  final prefs = await SharedPreferences.getInstance();
  for (final k in prefs.getKeys().toList()) {
    if (k.startsWith('usbPrinter_')) await prefs.remove(k);
  }
}
