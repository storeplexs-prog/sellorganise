import 'package:cloud_firestore/cloud_firestore.dart';

import 'data.dart';
import 'ims/logic.dart';
import 'ims/order_logic.dart';

/// How far an order has got. A file never moves an order backwards.
const _rank = {
  'Pending': 0,
  'Ready to ship': 1,
  'Shipped': 2,
  'Delivered': 3,
  'RTO': 4,
  'Customer return': 4,
  'Cancelled': 4,
};

/// Adds new orders and updates the status of known ones.
/// Returns (added, updated).
///
/// New orders dated before [stockFrom] that already left were not in the stock
/// count, so they take nothing out. A later return still comes back in.
Future<(int, int)> saveOrders(List<OrderRow> rows, String account,
    {String stockFrom = ''}) async {
  // Known order lines, by "order|sku" and by order alone. Files name an order
  // by its order ID or by the ID of one item.
  final line = <String, DocumentSnapshot<Map<String, dynamic>>>{};
  final whole = <String, List<DocumentSnapshot<Map<String, dynamic>>>>{};
  for (final d in (await col('orders').get()).docs) {
    final sku = cleanSku(s(d.data()['sku']));
    for (final id in {s(d.data()['orderId']), s(d.data()['itemId'])}) {
      if (id.isEmpty) continue;
      line['$id|$sku'.toLowerCase()] = d;
      (whole[id.toLowerCase()] ??= []).add(d);
    }
  }

  // Two items with the same SKU in one order become one line.
  final merged = <String, OrderRow>{};
  final items = <String>{};
  for (final r in rows) {
    final key = '${r.orderId}|${r.sku}'.toLowerCase();
    final old = merged[key];
    final newItem =
        r.itemId.isEmpty || items.add('$key|${r.itemId}'.toLowerCase());
    if (old == null) {
      merged[key] = r;
    } else if (newItem && r.itemId.isNotEmpty) {
      merged[key] = OrderRow(old.orderId, old.sku, old.qty + r.qty,
          amount: old.amount == null && r.amount == null
              ? null
              : (old.amount ?? 0) + (r.amount ?? 0),
          date: old.date,
          status: old.status,
          itemId: old.itemId,
          more: old.more);
    }
  }

  var added = 0, updated = 0, inBatch = 0;
  var b = db.batch();
  Future<void> wrote() async {
    if (++inBatch < 400) return;
    await b.commit();
    b = db.batch();
    inBatch = 0;
  }

  final done = <String>{};
  for (final e in merged.entries) {
    final r = e.value;
    final ids = [r.itemId, r.orderId]
        .where((id) => id.isNotEmpty)
        .map((id) => id.toLowerCase());
    var found = <DocumentSnapshot<Map<String, dynamic>>>[
      for (final id in ids)
        if (line['$id|${r.sku}'.toLowerCase()] != null)
          line['$id|${r.sku}'.toLowerCase()]!
    ].take(1).toList();
    // A return file without SKUs means the whole order.
    if (found.isEmpty && r.sku.isEmpty) {
      for (final id in ids) {
        if (whole[id] != null) {
          found = whole[id]!;
          break;
        }
      }
    }
    if (found.isNotEmpty) {
      // Earlier imports saved the item ID as the order ID, and wrapped SKUs.
      for (final old in found) {
        final data = old.data() ?? const <String, dynamic>{};
        final fix = <String, dynamic>{
          if (r.itemId.isNotEmpty &&
              r.orderId != r.itemId &&
              s(data['orderId']) == r.itemId) ...{
            'orderId': r.orderId,
            'itemId': r.itemId,
          },
          if (r.sku.isNotEmpty && s(data['sku']) != cleanSku(s(data['sku'])))
            'sku': cleanSku(s(data['sku'])),
          for (final m in r.more.entries)
            if (s(data[m.key]).isEmpty) m.key: m.value,
        };
        if (fix.isEmpty) continue;
        b.update(old.reference, fix);
        await wrote();
      }
      final next = r.status;
      if (next == null || next == 'Pending') continue;
      for (final old in found) {
        final now = s(old.data()?['status']);
        if (next == now || (_rank[next] ?? 0) < (_rank[now] ?? 0)) continue;
        if (!done.add(old.id)) continue;
        b.update(old.reference, {'status': next});
        updated++;
        await wrote();
      }
    } else {
      b.set(col('orders').doc(Uri.encodeComponent('$account|${e.key}')), {
        'orderId': r.orderId,
        if (r.itemId.isNotEmpty) 'itemId': r.itemId,
        'account': account,
        'sku': r.sku,
        'qty': r.qty,
        'amount': r.amount,
        'date': r.date ?? today(),
        'status': r.status ?? 'Pending',
        'notes': '',
        ...r.more,
        'createdAt': FieldValue.serverTimestamp(),
        if ((r.date ?? today()).compareTo(stockFrom) < 0 &&
            const {'Ready to ship', 'Shipped', 'Delivered'}.contains(r.status))
          'stockMove': 'out',
      });
      added++;
      await wrote();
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
        .add(OrderRow(id, sku, q > 0 ? q : 1,
            amount: n(x['amount']) > 0 ? n(x['amount']) : null,
            status: 'Ready to ship'));
  }
  // An order already there gets its value from the invoice, once.
  final price = <String, num>{
    for (final x in found)
      if (x is Map && n(x['amount']) > 0)
        s(x['orderId']).trim().toLowerCase(): n(x['amount'])
  };
  if (price.isNotEmpty) {
    for (final d in (await col('orders').get()).docs) {
      final v = price[s(d.data()['orderId']).toLowerCase()];
      if (v != null && d.data()['amount'] == null) {
        await d.reference.update({'amount': v});
      }
    }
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

/// What to print under each platform's labels, from the channels' Options
/// (settings/channel_<account>). A label only shows its platform, so a changed
/// switch of any account counts for the whole platform.
Map<String, Map<String, bool>> printOpts(
    Map<String, Map<String, dynamic>> channels) {
  final out = <String, Map<String, bool>>{};
  for (final e in channels.entries) {
    final name = e.key.replaceFirst('channel_', '').toLowerCase();
    for (final platform in const ['flipkart', 'meesho', 'amazon']) {
      if (!name.startsWith(platform)) continue;
      final o = out.putIfAbsent(
          platform, () => {'sku': true, 'date': false, 'shelf': false});
      if (e.value['printSku'] == false) o['sku'] = false;
      if (e.value['printDate'] == true) o['date'] = true;
      if (e.value['printShelf'] == true) o['shelf'] = true;
    }
  }
  return out;
}

/// Master SKU names and links for the label sorter's packing list.
Future<Map<String, Object>> labelMasters() async {
  final masters = <String, List<Object>>{};
  for (final d in (await col('masterSkus').get()).docs) {
    final m = d.data();
    final text = s(m['contents']).isNotEmpty ? s(m['contents']) : s(m['name']);
    masters[d.id] = [
      text,
      n(m['locks']),
      n(m['lights']),
      labelItems(d.id, m),
      Msku.fromMap(d.id, m).parts,
      Msku.fromMap(d.id, m).shelf,
    ];
  }
  final of = <String, String>{};
  for (final d in (await col('listingMap').get()).docs) {
    final m = s(d.data()['master']);
    if (m.isNotEmpty) of[s(d.data()['sku'])] = m;
  }
  final channels = <String, Map<String, dynamic>>{
    for (final d in (await col('settings').get()).docs)
      if (d.id.startsWith('channel_')) d.id: d.data()
  };
  return {'of': of, 'masters': masters, 'opts': printOpts(channels)};
}
