import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:sellorganise/data.dart' as data;

// Master SKU data for Meesho (BALAK BAZAAR). Generated from the master SKU map.
// [code, name, contents, locks, lights]
const List<List<Object>> masterSkuSeed = [
  ['MS-LOCK1', 'Cycle Lock (Single)', '1 lock', 1, 0],
  ['MS-LOCK2', 'Cycle Lock Pack of 2', '2 locks', 2, 0],
  ['MS-LIGHT-MC', 'Multicolour Light Pair', '2 multicolour lights', 0, 2],
  ['MS-LIGHT-BL', 'Blue Light Pair', '2 blue lights', 0, 2],
  ['MS-C1-M', 'Combo1-M', '1 lock + 2 multicolour lights', 1, 2],
  ['MS-C2-M', 'Combo2-M', '2 locks + 2 multicolour lights', 2, 2],
  ['MS-C3-M', 'Combo3-M', '1 lock + 4 multicolour lights', 1, 4],
  ['MS-C4-M', 'Combo4-M', '2 locks + 4 multicolour lights', 2, 4],
  ['MS-C1-B', 'Combo1-B', '1 lock + 2 blue lights', 1, 2],
  ['MS-C2-B', 'Combo2-B', '2 locks + 2 blue lights', 2, 2],
];

// [listing SKU, master code]
const List<List<String>> listingMapSeed = [
  ['BB-CycleLock-01', 'MS-LOCK1'],
  ['BB-CycleLock-02', 'MS-LOCK1'],
  ['BB-CycleLock-03', 'MS-LOCK1'],
  ['BB-CycleLock-04', 'MS-LOCK1'],
  ['BB-CycleLock-05', 'MS-LOCK1'],
  ['BB-CycleLock-06', 'MS-LOCK1'],
  ['BB-CycleLock-07', 'MS-LOCK1'],
  ['BB-CycleLock-08', 'MS-LOCK1'],
  ['BB-CycleLock-09', 'MS-LOCK1'],
  ['BB-CycleLock-10', 'MS-LOCK1'],
  ['BB-LockPack2-01', 'MS-LOCK2'],
  ['BB-LockPack2-02', 'MS-LOCK2'],
  ['BB-LockPack2-03', 'MS-LOCK2'],
  ['BB-LockPack2-04', 'MS-LOCK2'],
  ['BB-LockPack2-05', 'MS-LOCK2'],
  ['BB-LockPack2-06', 'MS-LOCK2'],
  ['BB-LockPack2-07', 'MS-LOCK2'],
  ['BB-LockPack2-08', 'MS-LOCK2'],
  ['BB-LockPack2-09', 'MS-LOCK2'],
  ['BB-LockPack2-10', 'MS-LOCK2'],
  ['BB-MultiLight-01', 'MS-LIGHT-MC'],
  ['BB-MultiLight-02', 'MS-LIGHT-MC'],
  ['BB-MultiLight-03', 'MS-LIGHT-MC'],
  ['BB-MultiLight-04', 'MS-LIGHT-MC'],
  ['BB-MultiLight-05', 'MS-LIGHT-MC'],
  ['BB-MultiLight-06', 'MS-LIGHT-MC'],
  ['BB-MultiLight-07', 'MS-LIGHT-MC'],
  ['BB-MultiLight-08', 'MS-LIGHT-MC'],
  ['BB-MultiLight-09', 'MS-LIGHT-MC'],
  ['BB-MultiLight-10', 'MS-LIGHT-MC'],
  ['BB-BlueLight-01', 'MS-LIGHT-BL'],
  ['BB-BlueLight-02', 'MS-LIGHT-BL'],
  ['BB-BlueLight-03', 'MS-LIGHT-BL'],
  ['BB-BlueLight-04', 'MS-LIGHT-BL'],
  ['BB-BlueLight-05', 'MS-LIGHT-BL'],
  ['BB-BlueLight-06', 'MS-LIGHT-BL'],
  ['BB-BlueLight-07', 'MS-LIGHT-BL'],
  ['BB-BlueLight-08', 'MS-LIGHT-BL'],
  ['BB-BlueLight-09', 'MS-LIGHT-BL'],
  ['BB-BlueLight-10', 'MS-LIGHT-BL'],
  ['BB-LockLight-Combo1-M-01', 'MS-C1-M'],
  ['BB-LockLight-Combo1-M-02', 'MS-C1-M'],
  ['BB-LockLight-Combo1-M-03', 'MS-C1-M'],
  ['BB-LockLight-Combo1-M-04', 'MS-C1-M'],
  ['BB-LockLight-Combo1-M-05', 'MS-C1-M'],
  ['BB-LockLight-Combo1-M-06', 'MS-C1-M'],
  ['BB-LockLight-Combo1-M-07', 'MS-C1-M'],
  ['BB-LockLight-Combo1-M-08', 'MS-C1-M'],
  ['BB-LockLight-Combo1-M-09', 'MS-C1-M'],
  ['BB-LockLight-Combo1-M-10', 'MS-C1-M'],
  ['BB-LockLight-Combo2-M-01', 'MS-C2-M'],
  ['BB-LockLight-Combo2-M-02', 'MS-C2-M'],
  ['BB-LockLight-Combo2-M-03', 'MS-C2-M'],
  ['BB-LockLight-Combo2-M-04', 'MS-C2-M'],
  ['BB-LockLight-Combo2-M-05', 'MS-C2-M'],
  ['BB-LockLight-Combo2-M-06', 'MS-C2-M'],
  ['BB-LockLight-Combo2-M-07', 'MS-C2-M'],
  ['BB-LockLight-Combo2-M-08', 'MS-C2-M'],
  ['BB-LockLight-Combo2-M-09', 'MS-C2-M'],
  ['BB-LockLight-Combo2-M-10', 'MS-C2-M'],
  ['BB-LockLight-Combo3-M-01', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-02', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-03', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-04', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-05', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-06', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-07', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-08', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-09', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-10', 'MS-C3-M'],
  ['BB-LockLight-Combo4-M-01', 'MS-C4-M'],
  ['BB-LockLight-Combo4-M-02', 'MS-C4-M'],
  ['BB-LockLight-Combo4-M-03', 'MS-C4-M'],
  ['BB-LockLight-Combo4-M-04', 'MS-C4-M'],
  ['BB-LockLight-Combo4-M-05', 'MS-C4-M'],
  ['BB-LockLight-Combo4-M-06', 'MS-C4-M'],
  ['BB-LockLight-Combo4-M-07', 'MS-C4-M'],
  ['BB-LockLight-Combo4-M-08', 'MS-C4-M'],
  ['BB-LockLight-Combo4-M-09', 'MS-C4-M'],
  ['BB-LockLight-Combo4-M-10', 'MS-C4-M'],
  ['BB-LockLight-Combo1-B-01', 'MS-C1-B'],
  ['BB-LockLight-Combo1-B-02', 'MS-C1-B'],
  ['BB-LockLight-Combo1-B-03', 'MS-C1-B'],
  ['BB-LockLight-Combo1-B-04', 'MS-C1-B'],
  ['BB-LockLight-Combo1-B-05', 'MS-C1-B'],
  ['BB-LockLight-Combo1-B-06', 'MS-C1-B'],
  ['BB-LockLight-Combo1-B-07', 'MS-C1-B'],
  ['BB-LockLight-Combo1-B-08', 'MS-C1-B'],
  ['BB-LockLight-Combo1-B-09', 'MS-C1-B'],
  ['BB-LockLight-Combo1-B-10', 'MS-C1-B'],
  ['BB-LockLight-Combo2-B-01', 'MS-C2-B'],
  ['BB-LockLight-Combo2-B-02', 'MS-C2-B'],
  ['BB-LockLight-Combo2-B-03', 'MS-C2-B'],
  ['BB-LockLight-Combo2-B-04', 'MS-C2-B'],
  ['BB-LockLight-Combo2-B-05', 'MS-C2-B'],
  ['BB-LockLight-Combo2-B-06', 'MS-C2-B'],
  ['BB-LockLight-Combo2-B-07', 'MS-C2-B'],
  ['BB-LockLight-Combo2-B-08', 'MS-C2-B'],
  ['BB-LockLight-Combo2-B-09', 'MS-C2-B'],
  ['BB-LockLight-Combo2-B-10', 'MS-C2-B'],
  ['BB-LockPack2-02-N', 'MS-LOCK2'],
  ['BB-LockPack2-07-N', 'MS-LOCK2'],
  ['BB-LockLight-Combo1-M-03-N', 'MS-C1-M'],
  ['BB-LockLight-Combo1-M-05-N', 'MS-C1-M'],
  ['BB-LockLight-Combo1-M-07-N', 'MS-C1-M'],
  ['BB-LockLight-Combo2-M-04-N', 'MS-C2-M'],
  ['BB-LockLight-Combo2-M-05-N', 'MS-C2-M'],
  ['BB-LockLight-Combo2-M-07-N', 'MS-C2-M'],
  ['BB-LockLight-Combo3-M-01-N', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-06-N', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-08-N', 'MS-C3-M'],
  ['BB-LockLight-Combo3-M-10-N', 'MS-C3-M'],
  ['BB-LockLight-Combo4-M-01-N', 'MS-C4-M'],
  ['BB-CableLock-1', 'MS-LOCK1'],
  ['BB-CableLockPack-2', 'MS-LOCK2'],
];

/// Sample SKUs and links for the page tests. The app itself adds none.
Future<void> seedSample() async {
  final products = await data.col('products').limit(1).get();
  if (products.docs.isEmpty) {
    final b = data.db.batch();
    for (final p in _seedProducts) {
      b.set(data.col('products').doc(), {
        'sku': p[0],
        'name': p[1],
        'account': p[2],
        'cost': null,
        'packing': null,
        'price': null,
        'stock': null,
        'lowStock': 5,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    await b.commit();
  }

  final masters = await data.col('masterSkus').limit(1).get();
  if (masters.docs.isEmpty) {
    final b = data.db.batch();
    for (final m in masterSkuSeed) {
      b.set(data.col('masterSkus').doc('${m[0]}'), {
        'code': m[0],
        'name': m[1],
        'contents': m[2],
        'locks': m[3],
        'lights': m[4],
        'account': 'Meesho (BALAK BAZAAR)',
      });
    }
    for (final l in listingMapSeed) {
      b.set(data.col('listingMap').doc(l[0]), {
        'sku': l[0],
        'master': l[1],
        'account': 'Meesho (BALAK BAZAAR)',
      });
    }
    await b.commit();
  }
}

// [sku, name, account]
const List<List<String>> _seedProducts = [
  ['BB-CableLock-1', 'Bicycle cable lock with 2 keys (pack of 1)', 'Meesho (BALAK BAZAAR)'],
  ['BB-CableLockPack-2', 'Cable lock pack of 2', 'Meesho (BALAK BAZAAR)'],
  ['BB-CableLockPack-2B', '2 steel wire cable locks with 4 keys', 'Meesho (BALAK BAZAAR)'],
  ['BB-RotiJali-1', 'Roti jali / grill', 'Meesho (BALAK BAZAAR)'],
  ['BB-CycleTyreLight-1', 'LED tyre valve cap lights (pair of 2)', 'Meesho (BALAK BAZAAR)'],
];
