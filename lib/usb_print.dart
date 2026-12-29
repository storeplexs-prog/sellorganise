import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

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

const labelSizes = {
  '0x0': 'Same as the page',
  '100x150': '100 x 150 mm (4 x 6 inch)',
  '100x100': '100 x 100 mm',
  '75x125': '75 x 125 mm (3 x 5 inch)',
  '75x100': '75 x 100 mm (3 x 4 inch)',
  '50x25': '50 x 25 mm',
};

/// What the person can set for printing, kept on the phone.
class PrintSettings {
  PrintSettings(
      {this.language = '',
      this.widthMm = 0,
      this.heightMm = 0,
      this.density = -1,
      this.speed = 0,
      this.gapMm = 2,
      this.copies = 1,
      this.shiftX = 0,
      this.shiftY = 0,
      this.flip = false});

  /// '' = find it by itself.
  String language;

  /// 0 = the size of the page.
  int widthMm, heightMm;

  /// -1 and 0 = as the printer is set.
  int density, speed;
  int gapMm, copies;

  /// Moves the print right and down, in mm.
  int shiftX, shiftY;
  bool flip;

  Map<String, Object> toMap() => {
        'language': language,
        'widthMm': widthMm,
        'heightMm': heightMm,
        'density': density,
        'speed': speed,
        'gapMm': gapMm,
        'copies': copies,
        'shiftX': shiftX,
        'shiftY': shiftY,
        'flip': flip,
      };

  static PrintSettings fromMap(Map<String, dynamic> m) {
    int i(String k, int or) => m[k] is num ? (m[k] as num).toInt() : or;
    return PrintSettings(
        language: m['language'] is String ? m['language'] as String : '',
        widthMm: i('widthMm', 0),
        heightMm: i('heightMm', 0),
        density: i('density', -1),
        speed: i('speed', 0),
        gapMm: i('gapMm', 2),
        copies: max(1, i('copies', 1)),
        shiftX: i('shiftX', 0),
        shiftY: i('shiftY', 0),
        flip: m['flip'] == true);
  }

  static Future<PrintSettings> load() async {
    final raw =
        (await SharedPreferences.getInstance()).getString('usbSettings');
    if (raw == null) return PrintSettings();
    try {
      return fromMap(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return PrintSettings();
    }
  }

  Future<void> save() async => (await SharedPreferences.getInstance())
      .setString('usbSettings', jsonEncode(toMap()));
}

int _dotsOf(int mm) => (mm * 203 / 25.4).round();

/// The language to try first, from what the printer says about itself.
String guessLanguage(String info, String name, int vendor) {
  final t = '$info $name'.toUpperCase();
  if (t.contains('4BARCODE')) return 'tspl';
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
      // Thin grey letters count as black, or they come out faint.
      if (grey < 190) out[y * row + (x >> 3)] |= 0x80 >> (x & 7);
    }
  }
  return (out, row);
}

/// The page turned a quarter to the right.
(Uint8List, int, int) turnPage(Uint8List rgba, int width, int height) {
  final out = Uint8List(rgba.length);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final from = (y * width + x) * 4;
      final to = (x * height + height - 1 - y) * 4;
      out.setRange(to, to + 4, rgba, from);
    }
  }
  return (out, height, width);
}

/// Whether a page must be turned to fill the label: a wide Meesho label on a
/// tall roll would otherwise print small in the middle. With no label size
/// chosen, the roll is taken to be tall.
bool needsTurn(int width, int height, PrintSettings set) {
  final wideLabel = set.widthMm > 0 &&
      set.heightMm > 0 &&
      set.widthMm > set.heightMm;
  return width != height && (width > height) != wideLabel;
}

/// One page as the bytes the printer takes.
Uint8List printJob(String language, Uint8List dots, int row, int height,
    [PrintSettings? settings]) {
  final set = settings ?? PrintSettings();
  final out = BytesBuilder();
  void text(String v) => out.add(ascii.encode(v));
  // On a chosen label size the page sits in the middle.
  final x = max(
      0,
      (set.widthMm > 0 ? (_dotsOf(set.widthMm) - row * 8) ~/ 2 : 0) +
          _dotsOf(set.shiftX));
  final y = max(
      0,
      (set.heightMm > 0 ? (_dotsOf(set.heightMm) - height) ~/ 2 : 0) +
          _dotsOf(set.shiftY));
  switch (language) {
    case 'zpl':
      final hex = StringBuffer();
      for (final b in dots) {
        hex.write(b.toRadixString(16).padLeft(2, '0'));
      }
      if (set.density >= 0) {
        text('~SD${(set.density * 2).toString().padLeft(2, '0')}');
      }
      text('^XA^PW${set.widthMm > 0 ? _dotsOf(set.widthMm) : x + row * 8}'
          '^LL${set.heightMm > 0 ? _dotsOf(set.heightMm) : y + height}'
          '${set.speed > 0 ? '^PR${set.speed}' : ''}'
          '${set.flip ? '^POI' : '^PON'}^FO$x,$y'
          '^GFA,${dots.length},${dots.length},$row,$hex^FS'
          '^PQ${set.copies}^XZ');
    case 'escpos':
      for (var copy = 0; copy < set.copies; copy++) {
        // In bands: small printers cannot hold a whole page.
        for (var at = 0; at < height; at += 256) {
          final h = min(256, height - at);
          out.add([0x1D, 0x76, 0x30, 0, row & 255, row >> 8, h & 255, h >> 8]);
          out.add(Uint8List.sublistView(dots, at * row, (at + h) * row));
        }
        out.add([0x1B, 0x64, 3]);
      }
    default:
      String mm(int px) => (px * 25.4 / 203).round().toString();
      final w = set.widthMm > 0 ? '${set.widthMm}' : mm(x + row * 8);
      final h = set.heightMm > 0 ? '${set.heightMm}' : mm(y + height);
      text('SIZE $w mm,$h mm\r\nGAP ${set.gapMm} mm,0 mm\r\n'
          '${set.density >= 0 ? 'DENSITY ${set.density}\r\n' : ''}'
          '${set.speed > 0 ? 'SPEED ${set.speed}\r\n' : ''}'
          'DIRECTION ${set.flip ? 0 : 1}\r\nCLS\r\n'
          'BITMAP $x,$y,$row,$height,0,');
      // TSPL prints the 0 bits.
      out.add(Uint8List.fromList([for (final b in dots) b ^ 0xFF]));
      text('\r\nPRINT 1,${set.copies}\r\n');
  }
  return out.toBytes();
}

/// A frame with crossed lines, to see size and position on the paper.
(Uint8List, int, int) testPattern(PrintSettings set) {
  final w = _dotsOf(set.widthMm > 0 ? set.widthMm : 75);
  final h = _dotsOf(set.heightMm > 0 ? set.heightMm : 100);
  final row = (w + 7) >> 3;
  final dots = Uint8List(row * h);
  void dot(int x, int y) => dots[y * row + (x >> 3)] |= 0x80 >> (x & 7);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final edge = x < 6 || y < 6 || x >= w - 6 || y >= h - 6;
      final cross = (x - y * w ~/ h).abs() < 2 || (x - (h - y) * w ~/ h).abs() < 2;
      // A black block at the top shows which way up it came out.
      final top = y > 24 && y < 64 && x > 24 && x < w ~/ 3;
      if (edge || cross || top) dot(x, y);
    }
  }
  return (dots, row, h);
}

const _usb = MethodChannel('sellorganise/usb');

/// Where the print is on a page: left, top, width, height. Null on a blank one.
(int, int, int, int)? inkBox(Uint8List rgba, int width, int height) {
  var left = width, top = height, right = -1, bottom = -1;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      // Dark and not see-through, as in [toDots].
      final grey = (rgba[i] * 3 + rgba[i + 1] * 6 + rgba[i + 2]) *
              rgba[i + 3] ~/
              2550 +
          255 -
          rgba[i + 3];
      if (grey >= 190) continue;
      left = min(left, x);
      right = max(right, x);
      top = min(top, y);
      bottom = max(bottom, y);
    }
  }
  if (right < 0) return null;
  return (left, top, right - left + 1, bottom - top + 1);
}

/// The part [box] of a page, set in the middle of a white page [wide] x [tall].
Uint8List cutPage(Uint8List rgba, int width, (int, int, int, int) box,
    int wide, int tall) {
  final (left, top, w, h) = box;
  final out = Uint8List(wide * tall * 4)..fillRange(0, wide * tall * 4, 255);
  final cw = min(w, wide), ch = min(h, tall);
  final x = (wide - cw) ~/ 2, y = (tall - ch) ~/ 2;
  for (var row = 0; row < ch; row++) {
    final from = ((top + row) * width + left) * 4;
    final to = ((y + row) * wide + x) * 4;
    out.setRange(to, to + cw * 4, rgba, from);
  }
  return out;
}

/// How much the print is made bigger or smaller to fill the room for it.
double fitScale(int width, int height, int wide, int tall) =>
    min(4, min(wide / width, tall / height));

/// Counted small, so a long file does not fill the phone's memory.
Future<int> _pageCount(Uint8List pdf) =>
    Printing.raster(pdf, dpi: 10).length;

/// Each page is fitted by itself, whichever marketplace made it: the white
/// edges are cut off, it is turned to suit the label and then made to fill it.
/// Null for a blank page.
Future<(Uint8List, int, int)?> _page(
    Uint8List pdf, int i, int most, PrintSettings set) async {
  var p = await Printing.raster(pdf, pages: [i], dpi: 203).first;
  var box = inkBox(p.pixels, p.width, p.height);
  if (box == null) return null;
  final turn = needsTurn(box.$3, box.$4, set);
  // The label: the chosen size, or else the page itself, turned the same way.
  final labelW = set.widthMm > 0
      ? _dotsOf(set.widthMm)
      : (turn ? p.height : p.width);
  final labelH = set.heightMm > 0
      ? _dotsOf(set.heightMm)
      : (turn ? p.width : p.height);
  final wide = min(labelW, most);
  // A thin white edge, 1.5 mm, so nothing is lost at the sides.
  const edge = 12;
  final scale = fitScale(turn ? box.$4 : box.$3, turn ? box.$3 : box.$4,
      wide - 2 * edge, labelH - 2 * edge);
  if ((scale - 1).abs() > 0.01) {
    p = await Printing.raster(pdf, pages: [i], dpi: 203 * scale).first;
    box = inkBox(p.pixels, p.width, p.height);
    if (box == null) return null;
  }
  // With no chosen size the whole label is kept, so the paper feeds as before.
  final keep = set.widthMm == 0 || set.heightMm == 0;
  final w = keep ? (turn ? labelH : wide) : box.$3;
  final h = keep ? (turn ? wide : labelH) : box.$4;
  var pixels = cutPage(p.pixels, p.width, box, w, h);
  var size = (w, h);
  if (turn) {
    final (turned, tw, th) = turnPage(pixels, w, h);
    pixels = turned;
    size = (tw, th);
  }
  final (dots, row) = toDots(pixels, size.$1, size.$2);
  return (dots, row, size.$2);
}

/// Asked once, before the first print: without it the print cannot be fitted
/// to the sticker. False when the question was closed.
Future<bool> _askSize(BuildContext context, PrintSettings set) async {
  final prefs = await SharedPreferences.getInstance();
  if (set.widthMm > 0 || prefs.getBool('usbSizeAsked') == true) return true;
  if (!context.mounted) return false;
  final picked = await showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('What is your label size?'),
      children: [
        for (final e in labelSizes.entries)
          SimpleDialogOption(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            onPressed: () => Navigator.pop(c, e.key),
            child: Text(e.value),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text('You can change it later in printer settings.'),
        ),
      ],
    ),
  );
  if (picked == null) return false;
  final p = picked.split('x');
  set.widthMm = int.parse(p[0]);
  set.heightMm = int.parse(p[1]);
  await set.save();
  await prefs.setBool('usbSizeAsked', true);
  return true;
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

/// The name of the printer plugged into the phone, or null.
Future<String?> usbPrinterName() async {
  try {
    final found =
        await _usb.invokeListMethod<Map<Object?, Object?>>('printers');
    if (found == null || found.isEmpty) return null;
    return '${found.first['name']}';
  } catch (_) {
    return null;
  }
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

    final set = await PrintSettings.load();
    if (!context.mounted || !await _askSize(context, set)) return;
    Future<void> send((Uint8List, int, int) page, String language) =>
        _usb.invokeMethod('send', {
          'id': id,
          'data': printJob(language, page.$1, page.$2, page.$3, set),
        });

    final prefs = await SharedPreferences.getInstance();
    final key = 'usbPrinter_${vendor}_${printer['product']}';
    final known = prefs.getString(key);
    var language = set.language.isNotEmpty ? set.language : known ?? '';
    var first = 0;
    if (!printerLanguages.containsKey(language)) {
      final info = await _usb.invokeMethod<String>('info', {'id': id}) ?? '';
      final best = guessLanguage(info, name, vendor);
      language = '';
      for (final l in [
        best,
        ...printerLanguages.keys.where((l) => l != best)
      ]) {
        final page = await _page(pdf, 0, _dots[l]!, set);
        if (page == null || !context.mounted) return;
        await send(page, l);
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
    final count = await _pageCount(pdf);
    if (!context.mounted) return;
    if (first >= count) return say('Sent 1 page to $name');
    final done = ValueNotifier(first);
    var stop = false, open = true;
    final navigator = Navigator.of(context, rootNavigator: true);
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text('Printing on $name'),
          content: ValueListenableBuilder(
            valueListenable: done,
            builder: (_, v, __) =>
                Column(mainAxisSize: MainAxisSize.min, children: [
              Text('$v / $count',
                  style: const TextStyle(
                      fontSize: 30, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              LinearProgressIndicator(value: v / count),
            ]),
          ),
          actions: [
            FilledButton.tonalIcon(
                onPressed: () => stop = true,
                icon: const Icon(Icons.stop_rounded),
                label: const Text('Stop')),
          ],
        ),
      ),
    ).then((_) => open = false));
    try {
      for (var i = first; i < count && !stop; i++) {
        final page = await _page(pdf, i, _dots[language]!, set);
        if (page != null && !stop) {
          await send(page, language);
          done.value = i + 1;
        }
      }
    } finally {
      if (open) navigator.pop();
    }
    say(stop
        ? 'Stopped after ${done.value} of $count'
        : 'Sent $count ${count == 1 ? 'page' : 'pages'} to $name');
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

/// Label size, darkness and the rest, with a test print.
class UsbPrinterPage extends StatefulWidget {
  const UsbPrinterPage({super.key});

  @override
  State<UsbPrinterPage> createState() => _UsbPrinterPageState();
}

class _UsbPrinterPageState extends State<UsbPrinterPage> {
  PrintSettings? _set;
  var _printer = 'Looking for a printer...';
  Timer? _timer;
  String? _asked;
  var _looking = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final set = await PrintSettings.load();
    if (mounted) setState(() => _set = set);
    await _look();
    if (mounted) {
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _look());
    }
  }

  /// Runs every two seconds, so a printer is picked up as soon as it is
  /// plugged in, and Android's "allow" question is asked once.
  Future<void> _look() async {
    if (_looking) return;
    _looking = true;
    var text = '';
    try {
      final found =
          await _usb.invokeListMethod<Map<Object?, Object?>>('printers');
      if (found != null && found.isNotEmpty) {
        final id = '${found.first['id']}';
        text = 'Connected: ${found.first['name']}';
        if (_asked != id) {
          _asked = id;
          if (await _usb.invokeMethod<bool>('permission', {'id': id}) != true) {
            text = '$text\nNot allowed yet. Tap refresh and press OK.';
          }
        }
      } else {
        _asked = null;
        final all = await _usb.invokeListMethod<String>('devices') ?? const [];
        text = all.isEmpty
            ? 'The phone sees nothing on the USB port.\nSwitch the printer on, '
                'turn on "OTG" in the phone\'s Settings and check the cable.'
            : 'No printer found. The phone sees:\n${all.join('\n')}';
      }
    } catch (e) {
      text = 'Could not look for a printer: $e';
    }
    _looking = false;
    if (mounted && text != _printer) setState(() => _printer = text);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _change(void Function() change) {
    setState(change);
    _set!.save();
  }

  Future<void> _test() async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    try {
      final found =
          await _usb.invokeListMethod<Map<Object?, Object?>>('printers');
      if (found == null || found.isEmpty) return say('No printer connected.');
      final id = '${found.first['id']}', name = '${found.first['name']}';
      if (await _usb.invokeMethod<bool>('permission', {'id': id}) != true) {
        return say('Printing needs your OK for the printer.');
      }
      final set = _set!;
      var language = set.language;
      if (language.isEmpty) {
        language = guessLanguage(
            await _usb.invokeMethod<String>('info', {'id': id}) ?? '',
            name,
            found.first['vendor'] as int);
      }
      final (dots, row, h) = testPattern(set);
      await _usb.invokeMethod('send',
          {'id': id, 'data': printJob(language, dots, row, h, set)});
      say('Test sent to $name');
    } on PlatformException catch (e) {
      say(e.message ?? 'Printing failed.');
    }
  }

  Widget _step(String name, String shown, VoidCallback less, VoidCallback more) =>
      ListTile(
        title: Text(name),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton.outlined(onPressed: less, icon: const Icon(Icons.remove)),
          SizedBox(
              width: 64,
              child: Text(shown, textAlign: TextAlign.center)),
          IconButton.outlined(onPressed: more, icon: const Icon(Icons.add)),
        ]),
      );

  Widget _choose(String name, String value, Map<String, String> from,
          ValueChanged<String> pick) =>
      ListTile(
        title: Text(name),
        subtitle: DropdownButton<String>(
          isExpanded: true,
          value: from.containsKey(value) ? value : from.keys.first,
          items: [
            for (final e in from.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value))
          ],
          onChanged: (v) => _change(() => pick(v!)),
        ),
      );

  Widget _group(String title, List<Widget> children) => Card(
        margin: const EdgeInsets.only(bottom: 14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 15)),
            ),
            ...children,
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final set = _set;
    return Scaffold(
      appBar: AppBar(title: const Text('USB printer settings'), actions: [
        IconButton(
            tooltip: 'Look again',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _asked = null;
              _look();
            }),
      ]),
      body: set == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(14), children: [
              Card(
                margin: const EdgeInsets.only(bottom: 14),
                child: ListTile(
                    contentPadding: const EdgeInsets.all(14),
                    leading: CircleAvatar(
                      backgroundColor: (_printer.startsWith('Connected')
                              ? Colors.green
                              : Colors.orange)
                          .withValues(alpha: 0.15),
                      child: Icon(Icons.print_rounded,
                          color: _printer.startsWith('Connected')
                              ? Colors.green
                              : Colors.orange),
                    ),
                    title: Text(_printer,
                        style: const TextStyle(fontWeight: FontWeight.w700))),
              ),
              _group('Paper', [
                _choose('Label size', '${set.widthMm}x${set.heightMm}', labelSizes,
                    (v) {
                  final p = v.split('x');
                  set.widthMm = int.parse(p[0]);
                  set.heightMm = int.parse(p[1]);
                }),
                _choose('Printer type', set.language,
                    {'': 'Find by itself', ...printerLanguages}, (v) {
                  set.language = v;
                  if (v.isEmpty) forgetPrinters();
                }),
                _step(
                    'Gap between labels (mm)',
                    '${set.gapMm}',
                    () => _change(() => set.gapMm = max(0, set.gapMm - 1)),
                    () => _change(() => set.gapMm = min(10, set.gapMm + 1))),
              ]),
              _group('Print quality', [
                _step(
                    'Darkness',
                    set.density < 0 ? 'Auto' : '${set.density}',
                    () => _change(
                        () => set.density = max(-1, set.density - 1)),
                    () => _change(
                        () => set.density = min(15, set.density + 1))),
                _step(
                    'Speed',
                    set.speed == 0 ? 'Auto' : '${set.speed}',
                    () => _change(() => set.speed = max(0, set.speed - 1)),
                    () => _change(() => set.speed = min(6, set.speed + 1))),
                _step(
                    'Copies',
                    '${set.copies}',
                    () => _change(() => set.copies = max(1, set.copies - 1)),
                    () => _change(() => set.copies = min(20, set.copies + 1))),
              ]),
              _group('Position', [
                _step(
                    'Move right (mm)',
                    '${set.shiftX}',
                    () => _change(() => set.shiftX--),
                    () => _change(() => set.shiftX++)),
                _step(
                    'Move down (mm)',
                    '${set.shiftY}',
                    () => _change(() => set.shiftY--),
                    () => _change(() => set.shiftY++)),
                SwitchListTile(
                    title: const Text('Print upside down'),
                    value: set.flip,
                    onChanged: (v) => _change(() => set.flip = v)),
              ]),
            ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50)),
              onPressed: set == null ? null : _test,
              icon: const Icon(Icons.print_rounded),
              label: const Text('Test print')),
        ),
      ),
    );
  }
}
