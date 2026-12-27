import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'data.dart';
import 'ims/logic.dart';
import 'ims/order_logic.dart';
import 'ims/store.dart';
import 'screens/ops_board.dart' show isUpcoming;

/// Automatic work: while the app is open, stock follows the orders.
/// Packed / shipped orders leave stock; returns, RTO and cancels come back.
/// Each order is moved once, even with the app open on two devices.

/// Orders whose stock could not be updated, for the Today page.
final ValueNotifier<List<String>> stockProblems = ValueNotifier(const []);

/// Only orders added after this feature was first used are touched, so old
/// orders never change today's counts.
Future<Timestamp> _since() async {
  final ref = col('settings').doc('auto');
  final got = (await ref.get()).data()?['since'];
  if (got is Timestamp) return got;
  final now = Timestamp.now();
  await ref.set({'since': now}, SetOptions(merge: true));
  return now;
}

Future<void> runAutoStock() async {
  final since = await _since();
  final orders = await col('orders')
      .where('createdAt', isGreaterThanOrEqualTo: since)
      .get();
  // Remembered, so a later cancel still knows the parcel had left.
  final made = [
    for (final d in orders.docs)
      if (d.data()['left'] != true &&
          const {'Shipped', 'Delivered'}
              .contains(s(d.data()['status'])))
        d.reference
  ];
  for (var i = 0; i < made.length; i += 400) {
    final batch = db.batch();
    for (final ref in made.skip(i).take(400)) {
      batch.update(ref, {'left': true});
    }
    await batch.commit();
  }
  final todo = [
    for (final d in orders.docs)
      if (_stepOf(d.data()) != null) d
  ];
  if (todo.isEmpty) {
    stockProblems.value = const [];
    return;
  }
  final raw = {
    for (final d in (await col('masterSkus').get()).docs) d.id: d.data()
  };
  final links = <String, String>{};
  for (final d in (await col('listingMap').get()).docs) {
    final m = s(d.data()['master']);
    if (m.isEmpty) continue;
    links['${s(d.data()['account'])}|${s(d.data()['sku'])}'.toLowerCase()] = m;
  }

  final problems = <String>[];
  for (final d in todo) {
    final o = d.data();
    final all = {
      for (final e in raw.entries) e.key: Msku.fromMap(e.key, e.value)
    };
    final sku = s(o['sku']).trim();
    final code = s(o['stockCode']).isNotEmpty
        ? s(o['stockCode'])
        : links['${s(o['account'])}|$sku'.toLowerCase()] ??
            findCode(sku, all.keys);
    final m = code == null ? null : all[code];
    if (m == null) {
      problems.add('${s(o['orderId'])}: SKU "$sku" is not linked');
      continue;
    }
    final step = _stepOf(o)!;
    final counted = m.isBundle && !m.kit
        ? m.parts.keys.every((c) => all[c]?.counted ?? false)
        : m.counted;
    final qty = n(o['qty']) <= 0 ? 1 : n(o['qty']);
    var mark = step == 'out' ? 'out' : 'in';
    var changes = <Change>[];
    if (step == 'out' && !counted) {
      mark = 'skip'; // the first stock count will already include it
    } else {
      final note = 'Order ${s(o['orderId'])}';
      final plan = planEntries([
        // A bundle without its own stock is damaged part by part.
        if (step == 'damage' && m.isBundle && !m.kit)
          for (final p in m.parts.entries)
            Entry(AdjType.stockTransfer, p.key, qty * p.value, note: note)
        else if (step == 'damage')
          Entry(AdjType.stockTransfer, m.code, qty, note: note)
        else
          Entry(step == 'out' ? AdjType.remove : AdjType.add, m.code, qty,
              good: !(step == 'in' && o['damaged'] == true), note: note),
      ], all);
      if (plan.errors.isNotEmpty) {
        problems.add('${s(o['orderId'])}: ${plan.errors.first}');
        continue;
      }
      changes = plan.changes;
      if (step == 'damage') mark = 'damaged';
    }
    final applied = await _apply(d.reference, o, m.code, mark, changes);
    if (!applied) continue;
    for (final c in changes) {
      final inv = Map<String, dynamic>.from(raw[c.code]!['inv'] as Map? ?? {});
      final cell = Map<String, dynamic>.from(inv[c.shelf] as Map? ?? {});
      cell[c.good ? 'good' : 'bad'] = c.after;
      inv[c.shelf] = cell;
      raw[c.code] = {...raw[c.code]!, 'inv': inv};
    }
  }
  stockProblems.value = problems;
}

String? _stepOf(Map<String, dynamic> o) => stockStep(
    s(o['status']), s(o['stockMove']),
    damaged: o['damaged'] == true,
    upcoming: isUpcoming(o, DateTime.now()),
    packed: isPacked(o),
    putaway: s(o['putaway']).isNotEmpty);

/// Writes the stock change and marks the order in one transaction.
Future<bool> _apply(DocumentReference<Map<String, dynamic>> order,
    Map<String, dynamic> seen, String code, String mark, List<Change> changes) {
  // The app does this by itself, whoever has it open.
  const by = 'System';
  return db.runTransaction<bool>((tx) async {
    final now = (await tx.get(order)).data();
    if (now == null || s(now['stockMove']) != s(seen['stockMove'])) {
      return false; // another device already did it
    }
    // All reads must come before the writes.
    final invs = <String, Map<String, dynamic>>{};
    for (final c in changes) {
      final ref = col('masterSkus').doc(c.code);
      final inv = invs[c.code] ??= Map<String, dynamic>.from(
          (await tx.get(ref)).data()?['inv'] as Map? ?? {});
      final cell = Map<String, dynamic>.from(inv[c.shelf] as Map? ?? {});
      final key = c.good ? 'good' : 'bad';
      cell[key] = n(cell[key]) + c.delta;
      inv[c.shelf] = cell;
    }
    for (final e in invs.entries) {
      tx.update(col('masterSkus').doc(e.key), {'inv': e.value});
    }
    for (final c in changes) {
      tx.set(col('stockMoves').doc(), {
        'code': c.code,
        'shelf': c.shelf,
        'good': c.good,
        'qty': c.delta,
        'stock': c.total,
        'type': c.label,
        'note': c.note,
        'source': 'Order',
        'orderId': s(seen['orderId']),
        'account': s(seen['account']),
        'by': by,
        'at': FieldValue.serverTimestamp(),
      });
    }
    tx.update(order, {'stockMove': mark, 'stockCode': code});
    return true;
  });
}

/// Runs [runAutoStock] whenever orders or SKU links change.
class AutoStock {
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _wait;
  Timer? _clock;
  bool _busy = false, _again = false;

  void start() {
    // An upcoming order opens by the clock, with nothing changing.
    _clock = Timer.periodic(const Duration(minutes: 5), (_) => _soon());
    for (final name in ['orders', 'listingMap']) {
      _subs.add(col(name).snapshots().listen((_) => _soon(),
          onError: (Object e) => debugPrint('auto $name: $e')));
    }
  }

  void _soon() {
    _wait?.cancel();
    _wait = Timer(const Duration(seconds: 2), _go);
  }

  Future<void> _go() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await runAutoStock();
      } while (_again);
    } catch (e) {
      debugPrint('auto stock: $e');
    } finally {
      _busy = false;
    }
  }

  void stop() {
    _clock?.cancel();
    _wait?.cancel();
    for (final x in _subs) {
      x.cancel();
    }
    _subs.clear();
  }
}
