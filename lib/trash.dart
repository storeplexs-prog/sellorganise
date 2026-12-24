import 'package:cloud_firestore/cloud_firestore.dart';

import 'data.dart';
import 'ims/store.dart' show myName;

/// Recycle bin: everything deleted in the app is kept and can be restored.

typedef DocRef = DocumentReference<Map<String, dynamic>>;

/// Moves documents to the bin. [relink] are channel SKU links to give back
/// to a restored master SKU.
Future<void> trashDocs(Iterable<DocRef> refs,
    {List<DocRef> relink = const []}) async {
  final list = refs.toList();
  for (var i = 0; i < list.length; i += 100) {
    final b = db.batch();
    for (final ref in list.skip(i).take(100)) {
      final data = (await ref.get()).data();
      if (data == null) continue;
      final name = ['title', 'orderId', 'sku', 'code', 'name', 'period']
          .map((k) => s(data[k]))
          .firstWhere((v) => v.isNotEmpty, orElse: () => ref.id);
      b.set(col('trash').doc(), {
        'path': ref.path,
        'data': data,
        'label': name,
        'kind': ref.parent.id,
        'relink': [for (final r in relink) r.path],
        'by': myName(),
        'at': FieldValue.serverTimestamp(),
      });
      b.delete(ref);
    }
    await b.commit();
  }
}

Future<void> restore(DocumentSnapshot<Map<String, dynamic>> item) async {
  final t = item.data()!;
  final ref = db.doc(s(t['path']));
  final b = db.batch();
  b.set(ref, Map<String, dynamic>.from(t['data'] as Map));
  for (final path in (t['relink'] as List? ?? const [])) {
    b.set(db.doc(s(path)), {'master': ref.id}, SetOptions(merge: true));
  }
  b.delete(item.reference);
  await b.commit();
}
