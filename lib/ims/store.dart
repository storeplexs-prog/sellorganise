import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../data.dart';
import '../team.dart';
import 'logic.dart';
import '../trash.dart';
import 'ledger.dart';

/// Firestore side of the IMS tab.
///
/// masterSkus/{code}: master SKUs and bundles, with stock in
///   inv.{shelf}.{good|bad}. listingMap: channel SKU -> master SKU.
/// stockMoves: adjustment log. shelves, categories, kitJobs, imsUploads.

class ChannelLink {
  const ChannelLink(this.id, this.sku, this.account, this.master,
      [this.title = '', this.archived = false]);
  final String id, sku, account, master, title;
  final bool archived;
}

class KitJob {
  const KitJob(this.id, this.code, this.qty, this.status, this.by, this.at);
  final String id, code, status, by;
  final num qty;
  final DateTime? at;
  bool get open => status == 'Open';
}

/// Everything the IMS pages show, kept live by ImsScreen.
class ImsData {
  ImsData({
    required this.all,
    required this.links,
    required this.shelves,
    required this.categories,
    required this.jobs,
    required this.accounts,
    List<(String, num)> holds = const [],
    this.blocks = const [],
  }) : blocked = withHolds(
            blockedFor(
                jobs.where((j) => j.open).map((j) => (j.code, j.qty)), all),
            holds,
            all);

  final Map<String, Msku> all;
  final List<ChannelLink> links;
  final List<String> shelves;

  /// name -> GST %
  final Map<String, String> categories;
  final List<KitJob> jobs;
  final List<String> accounts;
  final Map<String, num> blocked;

  /// The orders behind the holds, for the logs.
  final List<Hold> blocks;

  late final List<Msku> items = all.values.toList()
    ..sort((a, b) => a.code.toLowerCase().compareTo(b.code.toLowerCase()));

  late final Map<String, List<ChannelLink>> linksOf = () {
    final m = <String, List<ChannelLink>>{};
    for (final l in links) {
      if (l.master.isNotEmpty) m.putIfAbsent(l.master, () => []).add(l);
    }
    return m;
  }();

  num? sellableOf(Msku m) => sellable(m, all, blocked);

  /// Low or finished: active, counted and at or under the alert level.
  bool isLow(Msku m) {
    final v = sellableOf(m);
    return m.active && v != null && v <= m.low;
  }
}

String myName() {
  final m = me;
  if (m != null) {
    // Older records of the main login still carry the name "Owner".
    if (m.name == 'Owner') return 'Company admin';
    return m.name.isEmpty ? m.email : m.name;
  }
  try {
    return FirebaseAuth.instance.currentUser?.email ?? '';
  } catch (_) {
    return '';
  }
}

DocumentReference<Map<String, dynamic>> _master(String code) =>
    col('masterSkus').doc(code);

/// Saves stock changes and their log lines. [also] adds more writes to the
/// last batch (e.g. closing a kit job).
Future<void> saveChanges(List<Change> changes, String source,
    {void Function(WriteBatch b)? also}) async {
  const size = 200;
  final by = myName();
  for (var i = 0; i < changes.length || i == 0; i += size) {
    final b = db.batch();
    final part = changes.skip(i).take(size).toList();
    for (var k = 0; k < part.length; k++) {
      final c = part[k];
      b.set(
          _master(c.code),
          {
            'inv': {
              c.shelf: {
                c.good ? 'good' : 'bad':
                    c.exact ? c.after : FieldValue.increment(c.delta),
              }
            }
          },
          SetOptions(merge: true));
      b.set(col('stockMoves').doc(), {
        'code': c.code,
        'shelf': c.shelf,
        'good': c.good,
        'qty': c.delta,
        'stock': c.total,
        'type': c.label,
        'note': c.note,
        'source': source,
        'by': by,
        'n': i + k,
        'at': FieldValue.serverTimestamp(),
      });
    }
    if (i + size >= changes.length) also?.call(b);
    await b.commit();
  }
}

/// Writes many documents, 400 at a time, keeping their other fields.
Future<void> mergeDocs(Map<DocumentReference<Map<String, dynamic>>,
        Map<String, dynamic>> docs) async {
  final list = docs.entries.toList();
  for (var i = 0; i < list.length; i += 400) {
    final b = db.batch();
    for (final e in list.skip(i).take(400)) {
      b.set(e.key, e.value, SetOptions(mergeFields: e.value.keys.toList()));
    }
    await b.commit();
  }
}

Future<void> saveMaster(String code, Map<String, dynamic> d) =>
    mergeDocs({_master(code): {'code': code, ...d}});

Future<void> saveMasters(Map<String, Map<String, dynamic>> docs) =>
    mergeDocs({for (final e in docs.entries) _master(e.key): e.value});

/// Deletes a master SKU. Its channel SKUs go back to "Un-linked".
Future<void> deleteMaster(Msku m, ImsData d) async {
  final links = [
    for (final l in d.linksOf[m.code] ?? const <ChannelLink>[])
      col('listingMap').doc(l.id)
  ];
  await mergeDocs({for (final l in links) l: {'master': ''}});
  await trashDocs([_master(m.code)], relink: links);
}

Future<void> ensureNames(
    String collection, Iterable<String> names, Iterable<String> known) {
  final have = known.map((x) => x.toLowerCase()).toSet();
  return mergeDocs({
    for (final n in names)
      if (n.isNotEmpty && have.add(n.toLowerCase()))
        col(collection).doc(n): {'name': n},
  });
}

/// Links channel SKUs to master SKUs (master '' = keep it un-linked).
Future<void> saveLinks(List<LinkRow> rows, ImsData d) {
  final known = {
    for (final l in d.links) '${l.account}|${l.sku}'.toLowerCase(): l.id
  };
  return mergeDocs({
    for (final r in rows)
      col('listingMap').doc(known['${r.account}|${r.sku}'.toLowerCase()] ??
          Uri.encodeComponent('${r.account}|${r.sku}')): {
        'sku': r.sku,
        'account': r.account,
        'master': r.master,
      },
  });
}

/// Channel SKUs from a listing file. They wait under "Un-linked".
Future<void> saveListings(String account, Map<String, String> skus) =>
    mergeDocs({
      for (final e in skus.entries)
        col('listingMap').doc(Uri.encodeComponent('$account|${e.key}')): {
          'sku': e.key,
          'account': account,
          'master': '',
          'title': e.value,
        },
    });

Future<void> deleteLink(ChannelLink l) =>
    trashDocs([col('listingMap').doc(l.id)]);

Future<void> createKitJob(String code, num qty) {
  final t = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final id = 'KIT-${two(t.year % 100)}${two(t.month)}${two(t.day)}-'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  return col('kitJobs').doc(id).set({
    'code': code,
    'qty': qty,
    'status': 'Open',
    'by': myName(),
    'createdAt': FieldValue.serverTimestamp(),
  });
}

Future<void> finishKitJob(KitJob j, Plan plan) =>
    saveChanges(plan.changes, 'Kit Production', also: (b) {
      b.set(_master(j.code), {'kit': true}, SetOptions(merge: true));
      b.update(col('kitJobs').doc(j.id),
          {'status': 'Done', 'closedAt': FieldValue.serverTimestamp()});
    });

Future<void> cancelKitJob(KitJob j) => col('kitJobs').doc(j.id).update(
    {'status': 'Cancelled', 'closedAt': FieldValue.serverTimestamp()});

Future<void> logUpload(
        String kind, String file, int saved, List<String> errors) =>
    col('imsUploads').add({
      'kind': kind,
      'file': file,
      'saved': saved,
      'errors': errors.length,
      'errorLines': errors.take(500).toList(),
      'by': myName(),
      'at': FieldValue.serverTimestamp(),
    });
