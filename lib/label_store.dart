import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'data.dart';

/// Sorted labels are kept gzipped for this many days, then deleted.
const labelDays = 60;

/// The search key as it is stored: capitals, no spaces.
String labelKey(String text) => text.replaceAll(RegExp(r'\s+'), '').toUpperCase();

/// Days a label saved at [at] (milliseconds) still has.
int labelDaysLeft(int at, DateTime now) =>
    labelDays - now.difference(DateTime.fromMillisecondsSinceEpoch(at)).inDays;

/// The PDF back from what is stored.
Uint8List unpackLabel(Uint8List packed) =>
    Uint8List.fromList(GZipDecoder().decodeBytes(packed));

/// Saves what the label sorter sends and clears out old ones.
Future<int> saveLabels(List<dynamic> rows) async {
  var saved = 0;
  var batch = FirebaseFirestore.instance.batch();
  var waiting = 0;
  for (final x in rows) {
    if (x is! Map) continue;
    final id = s(x['id']).replaceAll('/', '_');
    final data = base64Decode(s(x['data']));
    // One database record holds at most 1 MB.
    if (id.isEmpty || data.length > 900000) continue;
    final invoice =
        s(x['invoice']).isEmpty ? null : base64Decode(s(x['invoice']));
    batch.set(col('labels').doc(id), {
      'orderId': s(x['orderId']),
      'keys': [for (final k in (x['keys'] as List? ?? const [])) '$k'],
      'platform': s(x['platform']),
      'sku': s(x['sku']),
      'at': DateTime.now().millisecondsSinceEpoch,
      'data': Blob(data),
      if (invoice != null && data.length + invoice.length <= 900000)
        'invoice': Blob(invoice),
      for (final f in ['awb', 'courier', 'msku', 'orderDate'])
        if (s(x[f]).isNotEmpty) f: s(x[f]),
      'qty': n(x['qty']),
    });
    saved++;
    if (++waiting == 8) {
      await batch.commit();
      batch = FirebaseFirestore.instance.batch();
      waiting = 0;
    }
  }
  if (waiting > 0) await batch.commit();
  await pruneLabels();
  return saved;
}

Future<void> pruneLabels() async {
  final old = DateTime.now()
      .subtract(const Duration(days: labelDays))
      .millisecondsSinceEpoch;
  final got =
      await col('labels').where('at', isLessThan: old).limit(100).get();
  for (final d in got.docs) {
    await d.reference.delete();
  }
}
