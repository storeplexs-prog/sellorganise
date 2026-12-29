/// Rows of the Inventory Adjustment Logs. Plain Dart, covered by tests.
library;

import 'logic.dart';

/// An upcoming order that only blocks stock so far.
class Hold {
  const Hold(this.code, this.qty, this.account, this.orderId, this.at);
  final String code, account, orderId;
  final num qty;
  final DateTime? at;
}

class LedgerRow {
  const LedgerRow(
      {required this.id,
      required this.sku,
      required this.bin,
      required this.qty,
      required this.stock,
      required this.sellable,
      required this.narration,
      required this.orderId,
      required this.account,
      required this.category,
      required this.by,
      required this.at});
  final String id, sku, bin, narration, orderId, account, category, by;
  final num qty, stock;
  final bool sellable;
  final DateTime? at;
}

final _orderNote = RegExp(r'^Order (\S+)(.*)$');

/// One saved stock change (a stockMoves document) as a row.
LedgerRow movedRow(String id, Map<String, dynamic> m, DateTime? at) {
  final note = '${m['note'] ?? ''}';
  final source = '${m['source'] ?? ''}';
  final qty = m['qty'] is num ? m['qty'] as num : 0;
  final found = _orderNote.firstMatch(note);
  final orderId = '${m['orderId'] ?? found?.group(1) ?? ''}';
  final category = source == 'Order'
      ? (m['type'] == 'Stock Transfer'
          ? 'Damaged'
          : qty < 0
              ? 'Order'
              : 'Return / Cancel')
      : source.startsWith('Excel')
          ? 'Excel'
          : source.isEmpty
              ? '${m['type'] ?? ''}'
              : source;
  var narration = note.isEmpty ? '${m['type'] ?? ''}' : note;
  if (source == 'Order' && found != null) {
    final how = qty < 0 ? 'Removed against' : 'Added back against';
    narration = '$how Order ID: $orderId${found.group(2)}';
  }
  return LedgerRow(
      id: id,
      sku: '${m['code'] ?? ''}',
      bin: '${m['shelf'] ?? ''}',
      qty: qty,
      stock: m['stock'] is num ? m['stock'] as num : 0,
      sellable: m['good'] != false,
      narration: narration,
      orderId: orderId,
      account: '${m['account'] ?? ''}',
      category: category,
      // The app takes order stock by itself, whoever had it open.
      by: source == 'Order'
          ? 'System'
          : '${m['by'] ?? ''}'.replaceFirst(RegExp(r'^Owner$'), 'Company admin'),
      at: at);
}

/// The stock blocked right now, newest first. A bundle blocks its parts.
/// [Stock] is what stays free after that order.
List<LedgerRow> blockedRows(
    List<Hold> holds, Map<String, Msku> all, Map<String, num> jobsBlocked) {
  final free = <String, num>{};
  final out = <LedgerRow>[];
  final oldest = [...holds]
    ..sort((a, b) => (a.at ?? DateTime(0)).compareTo(b.at ?? DateTime(0)));
  for (final h in oldest) {
    final m = all[h.code];
    if (m == null) continue;
    final parts = m.isBundle ? m.parts : {m.code: 1};
    for (final p in parts.entries) {
      final part = all[p.key];
      if (part == null) continue;
      final qty = p.value * h.qty;
      final left = (free[p.key] ?? part.good - (jobsBlocked[p.key] ?? 0)) - qty;
      free[p.key] = left;
      out.add(LedgerRow(
          id: 'block:${h.account}:${h.orderId}:${h.code}:${p.key}:${out.length}',
          sku: p.key,
          bin: part.homeShelf,
          qty: -qty,
          stock: left,
          sellable: true,
          narration: 'Blocked (upcoming order, still on the shelf): ${h.orderId}'
              '${m.isBundle ? ' (${h.qty} × ${h.code})' : ''}',
          orderId: h.orderId,
          account: h.account,
          category: 'Blocked',
          by: 'System',
          at: h.at));
    }
  }
  return out.reversed.toList();
}

/// The marketplace, told by the shape of the order number.
String portalOfOrder(String id) {
  if (RegExp(r'^OD\d{12,}').hasMatch(id)) return 'Flipkart';
  if (RegExp(r'^\d{3}-\d{7}-\d{7}').hasMatch(id)) return 'Amazon';
  if (RegExp(r'^\d{12,}_\d+$').hasMatch(id)) return 'Meesho';
  return '';
}
