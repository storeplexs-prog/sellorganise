import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'data.dart';
import 'label_store.dart';
import 'labels/merge.dart';
import 'labels/save.dart';
import 'otp.dart' show mailService;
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
  } else {
    final path = await saveLabelFile(name, bytes);
    if (context.mounted) toast(context, 'Saved: $path');
  }
}

/// Flipkart labels (with invoice) of the orders that have no saved label.
Future<(List<Uint8List>, Set<String>)> _flipkart(
    List<Map<String, dynamic>> orders) async {
  final pdfs = <Uint8List>[], got = <String>{};
  if (orders.isEmpty) return (pdfs, got);
  final list = await mailService({'action': 'api_list'});
  if (list['ok'] != true) return (pdfs, got);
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
      if (r['ok'] != true) continue;
      pdfs.add(base64Decode('${r['pdf']}'));
      got.addAll([for (final id in (r['orderIds'] as List?) ?? const []) '$id']);
    }
  }
  return (pdfs, got);
}

/// Downloads the labels, invoices or both of these orders as one PDF, in the
/// order given. Saved labels are used first, then the Flipkart API.
Future<Set<String>> downloadOrderDocs(BuildContext context,
    List<Map<String, dynamic>> orders, DocKind kind,
    {bool fresh = false}) async {
  final one = <String, Map<String, dynamic>>{
    for (final o in orders) s(o['orderId']): o
  };
  if (one.isEmpty) return {};
  toast(context, 'Getting ${one.length} ${one.length == 1 ? 'file' : 'files'}...');
  try {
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
    final pdfs = <Uint8List>[];
    final missing = <String>[];
    final used = <Map<String, dynamic>>{};
    for (final id in one.keys) {
      final l = found[id];
      final parts = [
        if (kind != DocKind.invoice) l?['data'],
        if (kind != DocKind.label) l?['invoice'],
      ].whereType<Blob>().toList();
      if (parts.isEmpty) {
        missing.add(id);
      } else if (used.add(l!)) {
        pdfs.addAll([for (final p in parts) unpackLabel(p.bytes)]);
      }
    }
    if (kind != DocKind.invoice && missing.isNotEmpty) {
      final (more, got) =
          await _flipkart([for (final id in missing) one[id]!]);
      pdfs.addAll(more);
      missing.removeWhere(got.contains);
    }
    final done = one.keys.toSet()..removeAll(missing);
    if (!context.mounted) return {};
    if (pdfs.isNotEmpty) {
      final what = switch (kind) {
        DocKind.label => 'labels',
        DocKind.invoice => 'invoices',
        DocKind.both => 'labels-invoices',
      };
      final bytes = await mergePdfs(pdfs);
      if (!context.mounted) return {};
      await savePdf(context,
          '$what-${DateTime.now().millisecondsSinceEpoch}.pdf', bytes);
    }
    if (context.mounted && missing.isNotEmpty) {
      await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text('Not found for ${missing.length} orders'),
                content: SizedBox(
                  width: 420,
                  child: SingleChildScrollView(
                      child: SelectableText(
                          '${missing.join('\n')}\n\nSort their labels once in Label sorting and they are kept here.')),
                ),
                actions: [
                  FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('OK'))
                ],
              ));
    }
    return done;
  } catch (e) {
    if (context.mounted) toast(context, 'Could not download: $e');
    return {};
  }
}
