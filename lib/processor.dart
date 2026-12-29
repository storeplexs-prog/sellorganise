import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'bulk.dart';
import 'data.dart';
import 'screens/ops_board.dart' show isUpcoming;
import 'otp.dart' show mailService;
import 'ims/logic.dart';
import 'rtd.dart';
import 'report_runs.dart';
import 'team.dart' show seesOrders;

/// Auto processor: moves new orders forward by itself while the app is open.
/// Schedules and "Auto Process Now" pack Flipkart orders, which makes their
/// label. With "manifest" ticked they are also marked ready to dispatch.
class AutoRules {
  const AutoRules(
      {this.on = false,
      this.pick = false,
      this.pack = false,
      this.accounts = const [],
      this.manifest = false,
      this.label = false,
      this.sla = '',
      this.limit = 0,
      this.noFlipkart = false});

  /// Leave Flipkart orders alone: the server runs their schedules.
  final bool noFlipkart;

  /// At most this many orders in one run; 0 means all.
  final int limit;

  /// Also add to today's manifest.
  final bool manifest;

  /// Without [manifest]: still pack Flipkart orders, so their label is ready.
  final bool label;

  /// Which orders by their ship-by time: see [slaNames].
  final String sla;

  /// New orders with stock are always put on a picklist. [pick] also marks
  /// them picked, [pack] also marks them packed.
  final bool on, pick, pack;

  /// Empty means every account.
  final List<String> accounts;

  AutoRules withoutFlipkart() => AutoRules(
      on: on,
      pick: pick,
      pack: pack,
      accounts: accounts,
      manifest: manifest,
      label: label,
      sla: sla,
      limit: limit,
      noFlipkart: true);

  static AutoRules from(Map<String, dynamic>? m) => AutoRules(
      on: m?['on'] == true,
      pick: m?['pick'] == true,
      pack: m?['pack'] == true,
      accounts: [for (final a in (m?['accounts'] as List?) ?? const []) '$a']);

  Map<String, dynamic> toMap() =>
      {'on': on, 'pick': pick, 'pack': pack, 'accounts': accounts};
}

/// Runs the processor at a set time on chosen days. Flipkart accounts are run
/// by the server. The others run while the app is open; if the app was closed
/// at that time, they run when it is opened that day.
class Schedule {
  const Schedule(
      {this.time = '09:00',
      this.days = const [1, 2, 3, 4, 5, 6, 7],
      this.on = true,
      this.accounts = const [],
      this.pick = false,
      this.pack = false,
      this.manifest = false,
      this.sla = '',
      this.emails = '',
      this.lastRun = ''});

  final String time, lastRun;

  /// 1 = Monday ... 7 = Sunday.
  final List<int> days;
  final bool on, pick, pack, manifest;

  /// See [slaNames]. [emails] are told after each run.
  final String sla, emails;

  /// Empty means every account.
  final List<String> accounts;

  static Schedule from(Map m) => Schedule(
      time: '${m['time'] ?? '09:00'}',
      days: [for (final d in (m['days'] as List?) ?? const []) (d as num).toInt()],
      on: m['on'] != false,
      accounts: [for (final a in (m['accounts'] as List?) ?? const []) '$a'],
      pick: m['pick'] == true,
      pack: m['pack'] == true,
      manifest: m['manifest'] == true,
      sla: '${m['sla'] ?? (m['todayOnly'] == true ? 'today' : '')}',
      emails: '${m['emails'] ?? ''}',
      lastRun: '${m['lastRun'] ?? ''}');

  Map<String, dynamic> toMap() => {
        'time': time,
        'days': days,
        'on': on,
        'accounts': accounts,
        'pick': pick,
        'pack': pack,
        'manifest': manifest,
        'sla': sla,
        'emails': emails,
        'lastRun': lastRun,
      };

  Schedule ran(String day) => from({...toMap(), 'lastRun': day});

  AutoRules get rules => AutoRules(
      on: true,
      pick: pick,
      pack: pack || manifest,
      manifest: manifest,
      label: true,
      sla: sla,
      accounts: accounts);
}

/// Ship-by choices: key -> words.
const slaNames = {
  '': 'All orders',
  '2': 'Breaching in 2 hours',
  '4': 'Breaching in 4 hours',
  '12': 'Breaching in 12 hours',
  '16': 'Breaching in 16 hours',
  '24': 'Breaching in 24 hours',
  '48': 'Breaching in 48 hours',
  '72': 'Breaching in 72 hours',
  'today': 'Orders up to today',
};

/// Whether an order must ship soon enough for [sla]. Without a ship-by time
/// the end of the order's day is taken.
bool withinSla(Map<String, dynamic> o, String sla, DateTime now) {
  if (sla.isEmpty) return true;
  final by = s(o['shipByAt']).isNotEmpty
      ? s(o['shipByAt'])
      : '${s(o['shipBy']).isNotEmpty ? s(o['shipBy']) : s(o['date'])} 23:59';
  if (sla == 'today') return by.substring(0, by.length < 10 ? by.length : 10)
          .compareTo(ymd(now)) <=
      0;
  final last = now.add(Duration(hours: int.tryParse(sla) ?? 0));
  String two(int v) => '$v'.padLeft(2, '0');
  return by.compareTo(
          '${ymd(last)} ${two(last.hour)}:${two(last.minute)}') <=
      0;
}

/// Whether [time] (HH:mm) on one of [days] has come and not been run today.
bool isDue(String time, List<int> days, String lastRun, DateTime now) {
  final clock =
      '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  return days.contains(now.weekday) &&
      lastRun != ymd(now) &&
      clock.compareTo(time) >= 0;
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
    String picklist,
    [DateTime? now]) {
  final clock = now ?? DateTime.now();
  final day = ymd(clock);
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
    if (m != null &&
        s(o['picklist']).isNotEmpty &&
        s(o['stockMove']) != 'out') {
      reserve(m, qtyOf(o));
    }
  }

  final waiting = [
    for (final e in orders.entries)
      if (s(e.value['picklist']).isEmpty &&
          s(e.value['status']) == 'Pending' &&
          !isUpcoming(e.value, clock) &&
          withinSla(e.value, rules.sla, clock) &&
          !(rules.noFlipkart &&
              s(e.value['account']).startsWith('Flipkart')) &&
          (rules.accounts.isEmpty ||
              rules.accounts.contains(s(e.value['account']))))
        e
  ]..sort((a, b) => s(a.value['date']).compareTo(s(b.value['date'])));

  for (final e in waiting) {
    if (rules.limit > 0 && out.changes.length >= rules.limit) break;
    final m = find(e.value);
    if (m == null) {
      out.held[e.key] = 'SKU not linked';
      continue;
    }
    // Its stock was taken when the order came.
    if (s(e.value['stockMove']) != 'out') {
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
    }
    out.changes[e.key] = {
      'picklist': picklist,
      'auto': true,
      if (rules.pick || rules.pack) 'picked': true,
      if (rules.pack) 'status': 'Ready to ship',
      if (rules.pack && rules.manifest) 'manifest': day,
    };
  }
  return out;
}

/// Reads orders and stock and works out what [rules] would do now.
Future<(List<QueryDocumentSnapshot<Map<String, dynamic>>>, AutoResult, String)>
    previewProcessor(AutoRules rules) async {
  final all = await col('orders').where('status', isEqualTo: 'Pending').get();
  // Upcoming orders cannot be packed yet.
  final got = [
    for (final d in all.docs)
      if (!isGhost(d.data()) && !isUpcoming(d.data(), DateTime.now())) d
  ];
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
      {for (final d in got) d.id: d.data()}, masters, links, rules, id);
  return (got, plan, id);
}

/// Reads orders and stock, and applies [rules] once.
Future<AutoResult> runProcessor(AutoRules rules) async {
  final (got, plan, id) = await previewProcessor(rules);
  final now = DateTime.now();
  final refs = {for (final d in got) d.id: d.reference};
  if (rules.pack && rules.manifest && plan.changes.isNotEmpty) {
    final byId = {for (final d in got) d.id: d.data()};
    final rtd =
        await readyOnPanel([for (final k in plan.changes.keys) byId[k]!], pack: true);
    for (final k in plan.changes.keys.toList()) {
      final order = s(byId[k]!['orderId']);
      if (rtd.ready.contains(order)) continue;
      if (rtd.packed.contains(order)) {
        plan.changes[k]!.remove('manifest');
      } else {
        plan.changes.remove(k);
        plan.held[k] = rtd.why[order] ?? 'Not marked ready';
      }
    }
  }
  // Packed on Flipkart first: the app never says so on its own.
  if (rules.pack && !rules.manifest && plan.changes.isNotEmpty) {
    final byId = {for (final d in got) d.id: d.data()};
    final flip = [
      for (final k in plan.changes.keys)
        if (s(byId[k]!['account']).startsWith('Flipkart')) k
    ];
    final rtd = await readyOnPanel([for (final k in flip) byId[k]!],
        pack: true, dispatch: false);
    for (final k in flip) {
      final order = s(byId[k]!['orderId']);
      if (rtd.ready.contains(order)) {
        plan.changes[k]!.addAll({'picked': true, 'status': 'Ready to ship'});
      } else {
        plan.changes.remove(k);
        plan.held[k] = rtd.why[order] ?? 'Label not made';
      }
    }
  }
  for (final e in plan.changes.entries) {
    await writeMany([refs[e.key]!], e.value);
  }
  if (plan.changes.isNotEmpty) {
    // History of runs, newest first, for the Auto Processor page.
    final history = col('settings').doc('autoRuns');
    final old = ((await history.get()).data()?['list'] as List?) ?? const [];
    final byId = {for (final d in got) d.id: d.data()};
    Map<String, dynamic> line(String k) => {
          'o': s(byId[k]!['orderId']),
          'a': s(byId[k]!['account']),
          's': s(byId[k]!['sku']),
          'c': s(byId[k]!['courier']),
          'q': n(byId[k]!['qty']),
        };
    await history.set({
      'list': [
        {
          'id': id,
          'at': now.millisecondsSinceEpoch,
          'held': plan.held.length,
          'channels': rules.accounts,
          'orders': [for (final k in plan.changes.keys) s(byId[k]!['orderId'])],
          // Kept short, so the history stays within one record.
          'lines': [for (final k in plan.changes.keys.take(250)) line(k)],
          'fails': [
            for (final e in plan.held.entries.take(60))
              {...line(e.key), 'why': e.value}
          ],
        },
        ...old.take(29),
      ]
    });
  }
  return plan;
}

/// Runs the processor whenever orders or the rules change.
class AutoProcessor {
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _rulesSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _ordersSub;
  Timer? _clock;
  bool _scheduling = false;
  AutoRules _rules = const AutoRules();
  bool _busy = false, _again = false;

  Future<void> _schedules() async {
    if (_scheduling || _busy) return;
    _scheduling = true;
    try {
      final ref = col('settings').doc('schedules');
      final saved = (await ref.get()).data();
      if (saved?['enabled'] == false) return;
      final list = [
        for (final m in (saved?['list'] as List?) ?? const [])
          Schedule.from(m as Map)
      ];
      final now = DateTime.now();
      for (final x in list) {
        if (!x.on || !isDue(x.time, x.days, x.lastRun, now)) continue;
        // Only Flipkart accounts: nothing for the app to do.
        if (x.accounts.isNotEmpty &&
            x.accounts.every((a) => a.startsWith('Flipkart'))) {
          continue;
        }
        if (!await _claim(ref, x, ymd(now))) continue;
        final AutoResult done;
        try {
          done = await runProcessor(x.rules.withoutFlipkart());
        } catch (_) {
          await _claim(ref, x, ''); // did not run: try again
          rethrow;
        }
        final emails = [
          s((await col('settings').doc('scheduleMail').get())
              .data()?['emails']),
          x.emails
        ].where((e) => e.isNotEmpty).join(',');
        if (emails.isNotEmpty &&
            (done.changes.isNotEmpty || done.held.isNotEmpty)) {
          await mailService({
            'action': 'notify',
            'emails': emails,
            'processed': done.changes.length,
            'held': done.held.length,
            'time': x.time,
          });
        }
      }
    } catch (e) {
      debugPrint('Schedule: $e');
    } finally {
      _scheduling = false;
    }
  }

  /// Marks today's run as this device's, so another device with the app open
  /// does not run the same schedule too. [day] '' gives it back.
  Future<bool> _claim(DocumentReference<Map<String, dynamic>> ref, Schedule x,
          String day) =>
      db.runTransaction<bool>((tx) async {
        final list = [
          for (final m
              in ((await tx.get(ref)).data()?['list'] as List?) ?? const [])
            Schedule.from(m as Map)
        ];
        final i = list.indexWhere((y) =>
            y.time == x.time &&
            y.accounts.join(',') == x.accounts.join(',') &&
            y.days.join(',') == x.days.join(','));
        if (i < 0 || (day.isNotEmpty && list[i].lastRun == day)) return false;
        list[i] = list[i].ran(day);
        tx.set(ref, {'list': [for (final y in list) y.toMap()]},
            SetOptions(merge: true));
        return true;
      });

  bool _reporting = false;

  Future<void> _reports() async {
    if (_reporting || !seesOrders) return;
    _reporting = true;
    try {
      await runDueReports();
    } catch (e) {
      debugPrint('Report schedule: $e');
    } finally {
      _reporting = false;
    }
  }

  void start() {
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      _schedules();
      _reports();
    });
    _schedules();
    _reports();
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
    _clock?.cancel();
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
