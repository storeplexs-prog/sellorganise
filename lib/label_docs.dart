import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_selector/file_selector.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:printing/printing.dart';

import 'data.dart';
import 'ims/logic.dart';
import 'import_orders.dart' show labelMasters;
import 'label_store.dart';
import 'labels/crop.dart';
import 'labels/merge.dart';
import 'labels/save.dart';
import 'otp.dart' show mailService;
import 'screens/order_table.dart' show whenText;
import 'ui.dart' show AppColors;
import 'usb_print.dart';
import 'widgets.dart';

/// What can be downloaded for an order.
enum DocKind { label, invoice, both }

/// Order ID -> the saved label record that has it.
Map<String, Map<String, dynamic>> matchLabels(
    Iterable<String> orderIds, Iterable<Map<String, dynamic>> labels) {
  final byKey = <String, Map<String, dynamic>>{};
  for (final l in labels) {
    for (final k in (l['keys'] as List?) ?? const []) {
      byKey['$k'] = l;
    }
  }
  return {
    for (final id in orderIds)
      if (byKey[labelKey(id)] != null) id: byKey[labelKey(id)]!
  };
}

/// Saves one PDF on this device and says where.
Future<void> savePdf(BuildContext context, String name, Uint8List bytes) async {
  if (kIsWeb) {
    await XFile.fromData(bytes, name: name, mimeType: 'application/pdf')
        .saveTo(name);
    if (context.mounted) toast(context, 'Downloaded $name');
  } else if (defaultTargetPlatform == TargetPlatform.android) {
    final path = await saveLabelFile(name, bytes, open: false);
    if (!context.mounted || path == null) return;
    toast(context, 'Saved: $path');
    // With the printer plugged in, pressing Print just prints.
    final plugged = await usbPrinterConnected();
    if (!context.mounted) return;
    if (plugged) {
      await usbPrint(context, bytes);
      return;
    }
    final choice = await showModalBottomSheet<String>(
        context: context,
        builder: (c) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(
                    leading: const Icon(Icons.usb_rounded,
                        color: AppColors.primary),
                    title: const Text('Print on USB printer'),
                    subtitle: const Text('Cable from the phone to the printer'),
                    onTap: () => Navigator.pop(c, 'usb')),
                ListTile(
                    leading: const Icon(Icons.print_rounded,
                        color: AppColors.primary),
                    title: const Text('Print'),
                    onTap: () => Navigator.pop(c, 'print')),
                ListTile(
                    leading: const Icon(Icons.picture_as_pdf_outlined),
                    title: const Text('Open PDF'),
                    onTap: () => Navigator.pop(c, 'open')),
                ListTile(
                    leading: const Icon(Icons.tune_rounded),
                    title: const Text('USB printer settings'),
                    onTap: () => Navigator.pop(c, 'settings')),
              ]),
            ));
    if (!context.mounted) return;
    if (choice == 'settings') {
      // After the settings, the same file can be printed.
      await Navigator.push(context,
          MaterialPageRoute(builder: (_) => const UsbPrinterPage()));
      if (context.mounted) await usbPrint(context, bytes);
    } else if (choice == 'usb') {
      await usbPrint(context, bytes);
    } else if (choice == 'print') {
      await Printing.layoutPdf(name: name, onLayout: (_) async => bytes);
    } else if (choice == 'open') {
      await OpenFilex.open(path);
    }
  } else {
    final path = await saveLabelFile(name, bytes);
    if (context.mounted) toast(context, 'Saved: $path');
  }
}

/// Shows the pages before they are saved or printed, so that cut or hidden
/// text is seen first. False = the person stopped: nothing is saved or marked.
Future<bool> previewPdf(
    BuildContext context, String title, Uint8List bytes) async {
  final ok = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Column(children: [
          const Padding(
            padding: EdgeInsets.all(10),
            child: Text('Check that no text is cut or hidden on any page.',
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          Expanded(
            child: PdfPreview(
              build: (_) async => bytes,
              useActions: false,
              onError: (context, error) => const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                      'The preview cannot be shown on this device. You can '
                      'still download the file and check it there.',
                      textAlign: TextAlign.center),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Wrap(spacing: 10, children: [
                OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel')),
                FilledButton.icon(
                    onPressed: () => Navigator.pop(context, true),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Looks right, print')),
              ]),
            ),
          ),
        ]),
      ),
    ),
  );
  return ok == true;
}

/// How labels can be ordered in one file.
const labelSorts = {
  '': 'As listed',
  'msku': 'Master SKU + Channel SKU',
  'sku': 'Channel SKU + Master SKU',
  'shelfAsc': 'Shelf ascending',
  'shelfDesc': 'Shelf descending',
  'type': 'Product type',
  'qty': 'Channel SKU + Master SKU + Quantity',
};

/// Folders inside the ZIP file.
const zipFolders = {
  'channel': 'Channel wise',
  'courier': 'Courier partner wise',
  'channelCourier': 'Channel, then courier',
};

/// The orders in the chosen label order. [productOf] finds the master SKU.
List<Map<String, dynamic>> sortForLabels(List<Map<String, dynamic>> orders,
    String sort, Msku? Function(Map<String, dynamic>) productOf) {
  if (sort.isEmpty || !labelSorts.containsKey(sort)) return orders;
  List<Comparable<Object?>> key(Map<String, dynamic> o) {
    final m = productOf(o);
    final sku = s(o['sku']).toLowerCase();
    final code = (m?.code ?? '').toLowerCase();
    return switch (sort) {
      'msku' => [code, sku],
      'sku' => [sku, code],
      'shelfAsc' || 'shelfDesc' => [(m?.shelf ?? '').toLowerCase(), code],
      'type' => [(m?.category ?? '').toLowerCase(), code],
      _ => [sku, code, n(o['qty'])],
    };
  }

  final keyed = [for (final o in orders) (key(o), o)];
  keyed.sort((a, b) {
    for (var i = 0; i < a.$1.length; i++) {
      final c = a.$1[i].compareTo(b.$1[i]);
      if (c != 0) return sort == 'shelfDesc' ? -c : c;
    }
    return 0;
  });
  return [for (final x in keyed) x.$2];
}

Future<Map<String, dynamic>> labelPrefs() async =>
    (await col('settings').doc('labelPrefs').get()).data() ?? const {};

Future<List<Map<String, dynamic>>> _sorted(
    List<Map<String, dynamic>> orders) async {
  final sort = s((await labelPrefs())['sort']);
  if (sort.isEmpty) return orders;
  final masters = {
    for (final d in (await col('masterSkus').get()).docs)
      d.id: Msku.fromMap(d.id, d.data())
  };
  final links = <String, String>{
    for (final d in (await col('listingMap').get()).docs)
      if (s(d.data()['master']).isNotEmpty)
        '${s(d.data()['account'])}|${s(d.data()['sku'])}'.toLowerCase():
            s(d.data()['master'])
  };
  return sortForLabels(orders, sort, (o) {
    final sku = s(o['sku']).trim();
    final code = links['${s(o['account'])}|$sku'.toLowerCase()] ??
        findCode(sku, masters.keys);
    return code == null ? null : masters[code];
  });
}

/// Flipkart labels (with invoice) of the orders that have no saved label.
/// Also says why Flipkart gave none.
Future<(List<Uint8List>, Set<String>, Map<String, String>)> _flipkart(
    List<Map<String, dynamic>> orders) async {
  final pdfs = <Uint8List>[], got = <String>{}, why = <String, String>{};
  if (orders.isEmpty) return (pdfs, got, why);
  final list = await mailService({'action': 'api_list'});
  if (list['ok'] != true) {
    for (final o in orders) {
      why[s(o['orderId'])] = '${list['error']}';
    }
    return (pdfs, got, why);
  }
  for (final a in list['list'] as List) {
    if ((a as Map)['portal'] != 'Flipkart') continue;
    final ids = [
      for (final o in orders)
        if (s(o['account']) == '${a['account']}') s(o['orderId'])
    ];
    for (var i = 0; i < ids.length; i += 50) {
      final part = ids.skip(i).take(50).toList();
      final r = await mailService({
        'action': 'api_fk_labels',
        'account': a['account'],
        'orderIds': part,
      });
      if (r['ok'] != true) {
        final error = '${r['error']}';
        for (final id in part) {
          why[id] = error == 'No shipment chosen.'
              ? 'Flipkart has no packed shipment for it (not packed yet, or already gone)'
              : error;
        }
        continue;
      }
      pdfs.add(base64Decode('${r['pdf']}'));
      got.addAll([for (final id in (r['orderIds'] as List?) ?? const []) '$id']);
    }
  }
  return (pdfs, got, why);
}

/// The files found for some orders: one PDF, the order IDs in it, and why the
/// others are not.
class OrderDocs {
  const OrderDocs(this.pdf, this.done, this.missing, {this.raw = false});

  /// The labels could not be cropped and are as the marketplace sent them.
  final bool raw;
  final Uint8List? pdf;
  final Set<String> done;
  final Map<String, String> missing;
}

/// Marketplace labels cropped to label size and put in order, invoices apart.
/// If cropping fails, the files as they came, and false.
Future<(Uint8List, Uint8List?, bool)> croppedLabels(
    List<Uint8List> pdfs) async {
  try {
    final prefs = await labelPrefs();
    final (label, invoice) = await cropLabels(pdfs, await labelMasters(),
        sort: s(prefs['sort']), size: s(prefs['size']), keep: (rows) => saveLabels(rows, mark: false));
    return (label, invoice, true);
  } catch (e) {
    debugPrint('Crop: $e');
    return (await mergePdfs(pdfs), null, false);
  }
}

/// Finds saved labels first, then asks the Flipkart API.
Future<OrderDocs> collectDocs(
    List<Map<String, dynamic>> orders, DocKind kind,
    {bool fresh = false}) async {
  final sorted = await _sorted(orders);
  final one = <String, Map<String, dynamic>>{
    for (final o in sorted) s(o['orderId']): o
  };
  final keys = [for (final id in one.keys) labelKey(id)];
  final records = <Map<String, dynamic>>[];
  // [fresh] makes them again from the marketplace instead of the saved ones.
  for (var i = 0; !fresh && i < keys.length; i += 30) {
    final got = await col('labels')
        .where('keys', arrayContainsAny: keys.skip(i).take(30).toList())
        .get();
    records.addAll([for (final d in got.docs) d.data()]);
  }
  final found = matchLabels(one.keys, records);
  bool has(String id) {
    final l = found[id];
    return [
      if (kind != DocKind.invoice) l?['data'],
      if (kind != DocKind.label) l?['invoice'],
    ].whereType<Blob>().isNotEmpty;
  }

  // A Flipkart parcel still waiting for pickup gets its label made again, so
  // the print time and the line under it are as of now. The saved one is used
  // only when Flipkart gives none.
  final ask = [
    for (final id in one.keys)
      if (!has(id) ||
          (s(one[id]!['status']) == 'Ready to ship' &&
              s(one[id]!['account']).startsWith('Flipkart')))
        one[id]!
  ];
  final (more, got, why) = await _flipkart(ask);
  final pdfs = <Uint8List>[];
  final missing = <String>[];
  final used = <Map<String, dynamic>>{};
  for (final id in one.keys) {
    if (got.contains(id)) continue;
    final l = found[id];
    if (!has(id)) {
      missing.add(id);
    } else if (used.add(l!)) {
      pdfs.addAll([
        for (final p in [
          if (kind != DocKind.invoice) l['data'],
          if (kind != DocKind.label) l['invoice'],
        ].whereType<Blob>())
          unpackLabel(p.bytes)
      ]);
    }
  }
  var raw = false;
  if (more.isNotEmpty) {
    final (label, invoice, ok) = await croppedLabels(more);
    raw = !ok;
    if (kind != DocKind.invoice || !ok) pdfs.add(label);
    if (kind != DocKind.label && invoice != null) pdfs.add(invoice);
  }
  return OrderDocs(
      pdfs.isEmpty ? null : await mergePdfs(pdfs),
      one.keys.toSet()..removeAll(missing),
      {
        for (final id in missing)
          id: s(one[id]!['status']) == 'Pending'
              ? 'Not packed yet, so there is no label'
              : why[id] ??
                  'No saved file. Sort its label once in Labels and it is kept',
      },
      raw: raw);
}

String _kindName(DocKind kind) => switch (kind) {
      DocKind.label => 'labels',
      DocKind.invoice => 'invoices',
      DocKind.both => 'labels-invoices',
    };

Future<void> _sayMissing(
        BuildContext context, Map<String, String> missing) =>
    showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
              title: Text('No file for ${missing.length} orders'),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                    child: SelectableText([
                  for (final e in missing.entries) '${e.key}\n   ${e.value}'
                ].join('\n'))),
              ),
              actions: [
                FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('OK'))
              ],
            ));

/// Before labels that were already downloaded are printed again, warns and asks
/// why. Returns the orders to print, or null to print nothing. A download that
/// failed is not marked, so it is never asked about.
Future<List<Map<String, dynamic>>?> guardReprint(
    BuildContext context, List<Map<String, dynamic>> orders) async {
  if ((await labelPrefs())['guard'] == false) return orders;
  final ids = {for (final o in orders) s(o['orderId'])}.toList()..remove('');
  // Read again: the list on screen can be old.
  final taken = <String, int>{};
  final refs = <DocumentReference<Map<String, dynamic>>>[];
  for (var i = 0; i < ids.length; i += 30) {
    final got = await col('orders')
        .where('orderId', whereIn: ids.skip(i).take(30).toList())
        .get();
    for (final d in got.docs) {
      if (d.data()['labelAt'] == null) continue;
      taken[s(d.data()['orderId'])] = n(d.data()['labelAt']).toInt();
      refs.add(d.reference);
    }
  }
  if (taken.isEmpty || !context.mounted) return orders;
  final fresh = [
    for (final o in orders)
      if (!taken.containsKey(s(o['orderId']))) o
  ];
  final why = TextEditingController();
  // '' = only the new ones, a reason = print everything again.
  final answer = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, set) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded,
            color: Colors.orange, size: 40),
        title: Text(taken.length == 1
            ? 'This label was already downloaded'
            : '${taken.length} labels were already downloaded'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Printing again can put two labels on parcels.'),
              const SizedBox(height: 8),
              Text([
                for (final e in taken.entries.take(8))
                  '${e.key}  ·  ${whenText(e.value)}',
                if (taken.length > 8) 'and ${taken.length - 8} more',
              ].join('\n')),
              const SizedBox(height: 12),
              TextField(
                  controller: why,
                  onChanged: (_) => set(() {}),
                  decoration: const InputDecoration(
                      labelText: 'Reason for printing again')),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          if (fresh.isNotEmpty)
            OutlinedButton(
                onPressed: () => Navigator.pop(context, ''),
                child: const Text('Only the new ones')),
          FilledButton(
              onPressed: why.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, why.text.trim()),
              child: const Text('Print again')),
        ],
      ),
    ),
  );
  if (answer == null) return null;
  if (answer.isEmpty) return fresh;
  final entry = {
    'at': DateTime.now().millisecondsSinceEpoch,
    'why': answer,
    'by': FirebaseAuth.instance.currentUser?.email ?? '',
  };
  for (final ref in refs) {
    await ref.update({
      'labelReprints': FieldValue.arrayUnion([entry])
    });
  }
  return orders;
}

/// Downloads the labels, invoices or both of these orders as one PDF, in the
/// chosen label order. Returns the order IDs that are in it.
Future<Set<String>> downloadOrderDocs(BuildContext context,
    List<Map<String, dynamic>> orders, DocKind kind,
    {bool fresh = false}) async {
  if (kind != DocKind.invoice && orders.isNotEmpty) {
    try {
      final chosen = await guardReprint(context, orders);
      if (chosen == null || !context.mounted) return {};
      orders = chosen;
    } catch (e) {
      if (context.mounted) toast(context, 'Could not check old downloads: $e');
      return {};
    }
  }
  final count = {for (final o in orders) s(o['orderId'])}.length;
  if (count == 0) return {};
  toast(context, 'Getting $count ${count == 1 ? 'file' : 'files'}...');
  try {
    final got = await collectDocs(orders, kind, fresh: fresh);
    if (!context.mounted) return {};
    if (got.pdf != null) {
      final files = got.done.length;
      if (kind != DocKind.invoice) {
        final go = await previewPdf(context,
            'Preview: $files ${files == 1 ? 'label' : 'labels'}', got.pdf!);
        if (!go || !context.mounted) return {};
      }
      await savePdf(context,
          '${_kindName(kind)}-${DateTime.now().millisecondsSinceEpoch}.pdf',
          got.pdf!);
      // Only now: a file that was not saved leaves the order unmarked.
      if (kind != DocKind.invoice) await markLabelled(got.done.toList());
    }
    if (context.mounted && got.raw) {
      toast(context, 'Could not crop: saved as the marketplace sent it');
    }
    if (context.mounted && got.missing.isNotEmpty) {
      await _sayMissing(context, got.missing);
    }
    return got.done;
  } catch (e) {
    if (context.mounted) toast(context, 'Could not download: $e');
    return {};
  }
}

String _safe(String v) {
  final t = v.replaceAll(RegExp(r'[^A-Za-z0-9 ()_-]'), '_').trim();
  return t.isEmpty ? 'Other' : t;
}

/// Labels, invoices and both, in folders, as one ZIP file.
Future<void> downloadOrderZip(
    BuildContext context, List<Map<String, dynamic>> orders) async {
  if (orders.isEmpty) return toast(context, 'No orders chosen');
  try {
    final chosen = await guardReprint(context, orders);
    if (chosen == null || chosen.isEmpty || !context.mounted) return;
    orders = chosen;
    toast(context, 'Making the ZIP...');
    final labelled = <String>{};
    final folders = s((await labelPrefs())['folders']);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final o in orders) {
      final account = _safe(s(o['account'])), courier = _safe(s(o['courier']));
      final path = switch (folders) {
        'courier' => courier,
        'channelCourier' => '$account/$courier',
        _ => account,
      };
      (groups[path] ??= []).add(o);
    }
    final zip = Archive();
    final missing = <String, String>{};
    for (final g in groups.entries) {
      for (final kind in DocKind.values) {
        final got = await collectDocs(g.value, kind);
        if (got.pdf != null) {
          zip.addFile(ArchiveFile(
              '${g.key}/${_kindName(kind)}.pdf', got.pdf!.length, got.pdf!));
        }
        if (kind == DocKind.label) {
          missing.addAll(got.missing);
          if (got.pdf != null) labelled.addAll(got.done);
        }
      }
    }
    if (!context.mounted) return;
    if (zip.files.isNotEmpty) {
      final bytes = Uint8List.fromList(ZipEncoder().encode(zip));
      final name = 'orders-${DateTime.now().millisecondsSinceEpoch}.zip';
      if (kIsWeb) {
        await XFile.fromData(bytes, name: name, mimeType: 'application/zip')
            .saveTo(name);
        if (context.mounted) toast(context, 'Downloaded $name');
      } else {
        final path = await saveLabelFile(name, bytes);
        if (context.mounted) toast(context, 'Saved: $path');
      }
      await markLabelled(labelled.toList());
    }
    if (context.mounted && missing.isNotEmpty) {
      await _sayMissing(context, missing);
    }
  } catch (e) {
    if (context.mounted) toast(context, 'ZIP not made: $e');
  }
}
