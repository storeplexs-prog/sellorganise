import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'bulk.dart';
import 'data.dart';
import 'ims/logic.dart';

/// Auto processor: moves new orders forward by itself while the app is open.
/// It changes the app only, never the marketplace.
class AutoRules {
  const AutoRules(
      {this.on = false,
      this.pick = false,
      this.pack = false,
      this.accounts = const []});

  /// New orders with stock are always put on a picklist. [pick] also marks
  /// them picked, [pack] also marks them packed.
  final bool on, pick, pack;

  /// Empty means every account.
  final List<String> accounts;

  static AutoRules from(Map<String, dynamic>? m) => AutoRules(
      on: m?['on'] == true,
      pick: m?['pick'] == true,
      pack: m?['pack'] == true,
      accounts: [for (final a in (m?['accounts'] as List?) ?? const []) '$a']);

  Map<String, dynamic> toMap() =>
      {'on': on, 'pick': pick, 'pack': pack, 'accounts': accounts};
}

class AutoResult {
  /// Orders to move now: id -> fields to write.
  final changes = <String, Map<String, dynamic>>{};

  /// Orders left alone: id -> why.
  final held = <String, String>{};
}

/// Decides what to do with the new orders. [orders] are all Pending orders by
/// id. Stock already promised to a picklist is not given twice.
AutoResult planAuto(
    Map<String, Map<String, dynamic>> orders,
    Map<String, Msku> masters,
    Map<String, String> links,
    AutoRules rules,
    String picklist) {
  final out = AutoResult();
  Msku? find(Map<String, dynamic> o) {
    final sku = s(o['sku']).trim();
    final code = links['${s(o['account'])}|$sku'.toLowerCase()] ??
        findCode(sku, masters.keys);
    return code == null ? null : masters[code];
  }

  num qtyOf(Map<String, dynamic> o) => n(o['qty']) <= 0 ? 1 : n(o['qty']);

  // Stock already promised. A bundle holds the stock of its parts.
  final blocked = <String, num>{};
  final own = <String, num>{}; // packed kits promised
  void reserve(Msku m, num qty) {
    if (!m.isBundle) {
      blocked[m.code] = (blocked[m.code] ?? 0) + qty;
      return;
    }
    final free = m.good - (own[m.code] ?? 0);
    final packed = free <= 0 ? 0 : (free < qty ? free : qty);
    own[m.code] = (own[m.code] ?? 0) + packed;
    for (final p in m.parts.entries) {
      blocked[p.key] = (blocked[p.key] ?? 0) + p.value * (qty - packed);
    }
  }

  for (final o in orders.values) {
    final m = find(o);
    if (m != null && s(o['picklist']).isNotEmpty) reserve(m, qtyOf(o));
  }

  final waiting = [
    for (final e in orders.entries)
      if (s(e.value['picklist']).isEmpty &&
          s(e.value['status']) == 'Pending' &&
          (rules.accounts.isEmpty ||
              rules.accounts.contains(s(e.value['account']))))
        e
  ]..sort((a, b) => s(a.value['date']).compareTo(s(b.value['date'])));

  for (final e in waiting) {
    final m = find(e.value);
    if (m == null) {
      out.held[e.key] = 'SKU not linked';
      continue;
    }
    final have = sellable(m, masters, blocked);
    if (have == null) {
      out.held[e.key] = 'Stock not counted';
      continue;
    }
    final need = qtyOf(e.value);
    if (have - (m.isBundle ? own[m.code] ?? 0 : 0) < need) {
      out.held[e.key] = 'Not enough stock';
      continue;
    }
    reserve(m, need);
    out.changes[e.key] = {
      'picklist': picklist,
      'auto': true,
      if (rules.pick || rules.pack) 'picked': true,
      if (rules.pack) 'status': 'Ready to ship',
    };
  }
  return out;
}

/// Reads orders and stock, and applies [rules] once.
Future<AutoResult> runProcessor(AutoRules rules) async {
  final got = await col('orders').where('status', isEqualTo: 'Pending').get();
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
  final now = DateTime.now();
  final id =
      'AUTO-${ymd(now)}-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
  final plan = planAuto(
      {for (final d in got.docs) d.id: d.data()}, masters, links, rules, id);
  final refs = {for (final d in got.docs) d.id: d.reference};
  for (final e in plan.changes.entries) {
    await writeMany([refs[e.key]!], e.value);
  }
  return plan;
}

/// Runs the processor whenever orders or the rules change.
class AutoProcessor {
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _rulesSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _ordersSub;
  AutoRules _rules = const AutoRules();
  bool _busy = false, _again = false;

  void start() {
    _rulesSub = col('settings').doc('processor').snapshots().listen((d) {
      _rules = AutoRules.from(d.data());
      _run();
    }, onError: (Object e) => debugPrint('Auto processor: $e'));
    _ordersSub = col('orders')
        .where('status', isEqualTo: 'Pending')
        .snapshots()
        .listen((_) => _run(),
            onError: (Object e) => debugPrint('Auto processor: $e'));
  }

  void stop() {
    _rulesSub?.cancel();
    _ordersSub?.cancel();
  }

  Future<void> _run() async {
    if (!_rules.on) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await runProcessor(_rules);
      } while (_again && _rules.on);
    } catch (e) {
      debugPrint('Auto processor: $e');
    } finally {
      _busy = false;
    }
  }
}
