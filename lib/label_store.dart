import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'data.dart';

/// Sorted labels are kept gzipped for this many days, then deleted.
const labelDays = 60;

/// Amazon allows its buyers' details to be kept for a shorter time.
const amazonLabelDays = 30;

int labelDaysFor(String platform) =>
    platform == 'Amazon' ? amazonLabelDays : labelDays;

/// The search key as it is stored: capitals, no spaces.
String labelKey(String text) => text.replaceAll(RegExp(r'\s+'), '').toUpperCase();

/// Days a label saved at [at] (milliseconds) still has.
int labelDaysLeft(int at, DateTime now, [String platform = '']) =>
    labelDaysFor(platform) -
    now.difference(DateTime.fromMillisecondsSinceEpoch(at)).inDays;

/// The PDF back from what is stored.
Uint8List unpackLabel(Uint8List packed) =>
    Uint8List.fromList(GZipDecoder().decodeBytes(packed));

/// Saves what the label sorter sends and clears out old ones.
/// [mark] notes the label as taken. A download marks it only once the file is
/// really saved.
Future<int> saveLabels(List<dynamic> rows, {bool mark = true}) async {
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
  // A label taken means the parcel is being made up (see Putaway).
  await markLabelled([
    if (mark)
      for (final x in rows)
      if (x is Map && s(x['orderId']).isNotEmpty) s(x['orderId'])
  ]);
  await pruneLabels();
  return saved;
}

/// Notes on these orders that their label was taken.
Future<void> markLabelled(List<String> ids) async {
  final all = ids.toSet().toList();
  final at = DateTime.now().millisecondsSinceEpoch;
  for (var i = 0; i < all.length; i += 30) {
    final got = await col('orders')
        .where('orderId', whereIn: all.skip(i).take(30).toList())
        .get();
    for (final d in got.docs) {
      if (d.data()['labelAt'] == null) {
        await d.reference.update({'labelAt': at});
      }
    }
  }
}

Future<void> pruneLabels() async {
  int before(int days) => DateTime.now()
      .subtract(Duration(days: days))
      .millisecondsSinceEpoch;
  final got =
      await col('labels').where('at', isLessThan: before(labelDays)).limit(100).get();
  for (final d in got.docs) {
    await d.reference.delete();
  }
  final amazon =
      await col('labels').where('platform', isEqualTo: 'Amazon').get();
  for (final d in amazon.docs) {
    if (n(d.data()['at']) < before(amazonLabelDays)) {
      await d.reference.delete();
    }
  }
}
