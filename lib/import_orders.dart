import 'package:cloud_firestore/cloud_firestore.dart';

import 'data.dart';
import 'ims/logic.dart';
import 'ims/order_logic.dart';

/// Adds new orders and updates the status of known ones.
/// Returns (added, updated).
Future<(int, int)> saveOrders(List<OrderRow> rows, String account) async {
  final have = <String, DocumentSnapshot<Map<String, dynamic>>>{};
  for (final d in (await col('orders').get()).docs) {
    final id = s(d.data()['orderId']);
    have['$id|${s(d.data()['sku'])}'.toLowerCase()] = d;
    have.putIfAbsent(id.toLowerCase(), () => d);
  }
  var added = 0, updated = 0, inBatch = 0;
  var b = db.batch();
  final fresh = <String>{};
  for (final r in rows) {
    final key = '${r.orderId}|${r.sku}'.toLowerCase();
    final old = have[key] ?? (r.sku.isEmpty ? have[r.orderId.toLowerCase()] : null);
    if (old != null) {
      // An older file must never put a packed order back to Pending.
      if (r.status == null ||
          r.status == 'Pending' ||
          r.status == s(old.data()?['status'])) {
        continue;
      }
      b.update(old.reference, {'status': r.status});
      updated++;
    } else {
      if (!fresh.add(key)) continue;
      b.set(col('orders').doc(Uri.encodeComponent('$account|$key')), {
        'orderId': r.orderId,
        'account': account,
        'sku': r.sku,
        'qty': r.qty,
        'amount': r.amount,
        'date': r.date ?? today(),
        'status': r.status ?? 'Pending',
        'notes': '',
        'createdAt': FieldValue.serverTimestamp(),
      });
      added++;
    }
    if (++inBatch == 400) {
      await b.commit();
      b = db.batch();
      inBatch = 0;
    }
  }
  if (inBatch > 0) await b.commit();
  return (added, updated);
}

/// Orders read from sorted Meesho labels. The account comes from the SKU link.
Future<int> saveLabelOrders(List<dynamic> found) async {
  final accounts = [
    for (final d in (await col('accounts').orderBy('order').get()).docs)
      s(d.data()['name'])
  ];
  final meesho = accounts.firstWhere(
      (a) => a.toLowerCase().contains('meesho'),
      orElse: () => 'Meesho (BALAK BAZAAR)');
  final accountOf = <String, String>{};
  for (final d in (await col('listingMap').get()).docs) {
    final a = s(d.data()['account']);
    if (a.toLowerCase().contains('meesho')) {
      accountOf[s(d.data()['sku']).toLowerCase()] = a;
    }
  }
  final byAccount = <String, List<OrderRow>>{};
  for (final x in found) {
    if (x is! Map) continue;
    final id = s(x['orderId']).trim(), sku = s(x['sku']).trim();
    if (id.isEmpty) continue;
    final q = n(x['qty']);
    byAccount
        .putIfAbsent(accountOf[sku.toLowerCase()] ?? meesho, () => [])
        .add(OrderRow(id, sku, q > 0 ? q : 1, status: 'Ready to ship'));
  }
  var added = 0;
  for (final e in byAccount.entries) {
    // A label never moves a known order back to an earlier status.
    final known = {
      for (final d in (await col('orders').get()).docs)
        s(d.data()['orderId']).toLowerCase()
    };
    added += (await saveOrders([
      for (final r in e.value)
        if (!known.contains(r.orderId.toLowerCase())) r
    ], e.key))
        .$1;
  }
  return added;
}

/// What is inside one master SKU, for printing on its label: the items only,
/// never the product title. Empty when the app has not been told.
String labelItems(String code, Map<String, dynamic> m) {
  if (s(m['contents']).isNotEmpty) return s(m['contents']);
  final parts = Msku.fromMap(code, m).parts;
  return parts.entries.map((e) => '${e.value} x ${e.key}').join(' + ');
}

/// Master SKU names and links for the label sorter's packing list.
Future<Map<String, Object>> labelMasters() async {
  final masters = <String, List<Object>>{};
  for (final d in (await col('masterSkus').get()).docs) {
    final m = d.data();
    final text = s(m['contents']).isNotEmpty ? s(m['contents']) : s(m['name']);
    masters[d.id] = [text, n(m['locks']), n(m['lights']), labelItems(d.id, m)];
  }
  final of = <String, String>{};
  for (final d in (await col('listingMap').get()).docs) {
    final m = s(d.data()['master']);
    if (m.isNotEmpty) of[s(d.data()['sku'])] = m;
  }
  return {'of': of, 'masters': masters};
}
