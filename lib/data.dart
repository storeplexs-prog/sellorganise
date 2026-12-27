import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';


/// Shared data helpers for SellOrganise.
FirebaseFirestore db = FirebaseFirestore.instance;

CollectionReference<Map<String, dynamic>> col(String name) =>
    db.collection(name);

typedef Doc = QueryDocumentSnapshot<Map<String, dynamic>>;

const String allAccounts = 'All accounts';
const List<String> priorities = ['High', 'Medium', 'Low'];
const List<String> taskStatuses = ['To do', 'In progress', 'Done'];
const List<String> orderStatuses = [
  'Pending',
  'Ready to ship',
  'Shipped',
  'Delivered',
  'Cancelled',
  'RTO',
  'Customer return',
];

const List<String> defaultAccounts = [
  'Flipkart (Storeplexs)',
  'Flipkart (BalakBazaar)',
  'Amazon (STOREPLEXS)',
  'Amazon (BALAK BAZAAR)',
  'Meesho (BALAK BAZAAR)',
  'Meesho (STOREPLEXS)',
  'Etsy (preciousinlay)',
  'Shopify (Dreamora Crafts)',
];

final NumberFormat _money =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final DateFormat dayFmt = DateFormat('EEE, d MMM yyyy');
final DateFormat _ymd = DateFormat('yyyy-MM-dd');

String rs(num? v) => _money.format(v ?? 0);
String ymd(DateTime d) => _ymd.format(d);
String today() => ymd(DateTime.now());

/// Reads a number from a Firestore value (or 0).
num n(dynamic v) {
  if (v is num) return v;
  return num.tryParse('${v ?? ''}') ?? 0;
}

/// A half copy of an order left by an earlier sync fault: only marketplace
/// details, with no account, SKU or saved date.
bool isGhost(Map<String, dynamic> o) =>
    !o.containsKey('account') &&
    !o.containsKey('sku') &&
    !o.containsKey('createdAt');

/// Reads text from a Firestore value (or '').
String s(dynamic v) => v == null ? '' : '$v';

DateTime? parseDate(dynamic v) {
  if (v is String && v.isNotEmpty) return DateTime.tryParse(v);
  return null;
}

/// How many different orders these lines are: one order ID counts once,
/// however many lines it has. Lines without an ID count one each.
int orderCount(Iterable<Map<String, dynamic>> lines) {
  final ids = <String>{};
  var blank = 0;
  for (final o in lines) {
    final id = s(o['orderId']).trim().toLowerCase();
    id.isEmpty ? blank++ : ids.add(id);
  }
  return ids.length + blank;
}

/// The lines without repeats of the same order ID and SKU, so that an order
/// saved twice adds its amount and pieces only once.
List<Map<String, dynamic>> oncePerLine(Iterable<Map<String, dynamic>> lines) {
  final seen = <String>{};
  return [
    for (final o in lines)
      if (s(o['orderId']).trim().isEmpty ||
          seen.add('${s(o['orderId']).trim()}|${s(o['sku']).trim()}'
              .toLowerCase()))
        o
  ];
}

/// Renames an account everywhere it is written, so its orders and links stay
/// with it.
Future<void> renameAccount(String from, String to) async {
  if (from == to || from.isEmpty || to.isEmpty) return;
  for (final name in ['orders', 'listingMap', 'pnl', 'tasks', 'accounts']) {
    final field = name == 'accounts' ? 'name' : 'account';
    final docs = (await col(name).where(field, isEqualTo: from).get()).docs;
    final merge = name == 'accounts' &&
        (await col(name).where(field, isEqualTo: to).get()).docs.isNotEmpty;
    for (var i = 0; i < docs.length; i += 400) {
      final b = db.batch();
      for (final d in docs.skip(i).take(400)) {
        // Two accounts becoming one must not leave the name twice.
        merge ? b.delete(d.reference) : b.update(d.reference, {field: to});
      }
      await b.commit();
    }
  }
}

/// Early account names, and what each is really called.
const accountRenames = {
  'Flipkart (old account)': 'Flipkart (Storeplexs)',
  'storeplexs fk': 'Flipkart (Storeplexs)',
  'BalakBazaar fk': 'Flipkart (BalakBazaar)',
  'Amazon (old account)': 'Amazon (STOREPLEXS)',
  'Amazon (new account)': 'Amazon (BALAK BAZAAR)',
};

Future<void> fixAccountNames() async {
  final names = {
    for (final d in (await col('accounts').get()).docs) s(d.data()['name'])
  };
  for (final e in accountRenames.entries) {
    if (names.contains(e.key)) await renameAccount(e.key, e.value);
  }
}

/// Profit for one sales & P&L entry.
num profitOf(Map<String, dynamic> e) =>
    n(e['sales']) -
    n(e['returns']) -
    n(e['fees']) -
    n(e['shipping']) -
    n(e['productCost']) -
    n(e['packing']) -
    n(e['ads']);

/// First-time data: accounts, the 7-day plan, known results.
Future<void> seedIfEmpty() async {
  await fixAccountNames();
  // Sample data is for a new app only. Deleting it must not bring it back.
  final flag = col('settings').doc('seed');
  if ((await flag.get()).data()?['done'] == true) return;
  final acc = await col('accounts').limit(1).get();
  if (acc.docs.isNotEmpty) {
    await flag.set({'done': true});
    return;
  }
  {
    final b = db.batch();
    for (var i = 0; i < defaultAccounts.length; i++) {
      b.set(col('accounts').doc(), {'name': defaultAccounts[i], 'order': i});
    }
    await b.commit();
  }

  final tasks = await col('tasks').limit(1).get();
  if (tasks.docs.isEmpty) {
    final b = db.batch();
    for (final t in _seedTasks) {
      b.set(col('tasks').doc(), {
        'title': t[0],
        'account': t[1],
        'date': t[2],
        'daily': t[2] == null,
        'priority': t[3],
        'status': 'To do',
        'notes': t[4] ?? '',
        'doneDates': <String>[],
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    await b.commit();
  }

  final pnl = await col('pnl').limit(1).get();
  if (pnl.docs.isEmpty) {
    final b = db.batch();
    b.set(col('pnl').doc(), {
      'account': 'Meesho (BALAK BAZAAR)',
      'period': 'Payouts due 16-23 Dec 2026',
      'orders': 132,
      'sales': 6493.97,
      'returns': 1117,
      'fees': 0,
      'shipping': 0,
      'productCost': 0,
      'packing': 0,
      'ads': 1261.18,
      'notes':
          '97 delivered, 7 customer returns, 28 RTO. Meesho fees and shipping are already taken out of sales. Add product cost and packing.',
      'createdAt': FieldValue.serverTimestamp(),
    });
    b.set(col('pnl').doc(), {
      'account': 'Shopify (Dreamora Crafts)',
      'period': 'Nov 2026',
      'orders': 1,
      'sales': 19.98,
      'returns': 0,
      'fees': 0,
      'shipping': 0,
      'productCost': 0,
      'packing': 0,
      'ads': 0,
      'notes': 'Looks like a test order (₹999 with ₹979 discount).',
      'createdAt': FieldValue.serverTimestamp(),
    });
    await b.commit();
  }
  await flag.set({'done': true});
}

// [title, account, date (null = every day), priority, notes]
const List<List<String?>> _seedTasks = [
  ['Dispatch orders on all portals', allAccounts, null, 'High', 'Before courier pickup time'],
  ['Update stock and sync to all seller panels', allAccounts, null, 'High', 'Stops overselling'],
  ['Reply to customer WhatsApp, calls and portal messages', allAccounts, null, 'Medium', 'Mon-Sat 10am-7pm'],
  ['Post 1 reel or post on Instagram', 'Shopify (Dreamora Crafts)', null, 'Medium', 'dreamoracraftsofficial'],
  ['List cycle locks: single and Pack of 2', 'Flipkart (BalakBazaar)', '2026-12-16', 'High', "SKU starts with BB-. Don't write 'Buy 1 Get 1'"],
  ['Copy best-selling grill listings to this account', 'Flipkart (BalakBazaar)', '2026-12-16', 'High', 'New wording, price ₹10 below old account'],
  ['Check grill listings: ratings, stock, free offers', 'Flipkart (Storeplexs)', '2026-12-16', 'Medium', null],
  ['Use trademark application to raise brand complaint', 'Flipkart (Storeplexs)', '2026-12-17', 'High', 'Remove other seller from grill listing (Flipkart + Amazon)'],
  ['List grill and cycle locks', 'Meesho (BALAK BAZAAR)', '2026-12-17', 'High', null],
  ['Get quotes for a real stainless steel grill', allAccounts, '2026-12-17', 'Medium', null],
  ['List best-selling grill', 'Amazon (BALAK BAZAAR)', '2026-12-18', 'High', 'Price to be decided'],
  ['Apply for Flipkart Minutes, Amazon Now and Blinkit (Delhi)', allAccounts, '2026-12-18', 'High', 'Prem Vihar GST address'],
  ['Follow up on Meesho API ticket', 'Meesho (BALAK BAZAAR)', '2026-12-18', 'Low', null],
  ['Check cable lock listings: stock, returns, reviews', 'Meesho (STOREPLEXS)', '2026-12-19', 'Medium', 'SKU starts with SP-'],
  ['Make and list first 3 digital products', 'Etsy (preciousinlay)', '2026-12-20', 'Medium', 'Planners / checklists'],
  ['Change Pinterest pin links to preciousinlay.etsy.com', 'Etsy (preciousinlay)', '2026-12-20', 'Medium', null],
  ['Connect Razorpay, check policies, place a test order', 'Shopify (Dreamora Crafts)', '2026-12-21', 'High', null],
  ['Move Etsy inlay listings to Shopify', 'Shopify (Dreamora Crafts)', '2026-12-21', 'Medium', null],
  ['Check listing health, fix inactive listings', 'Amazon (STOREPLEXS)', '2026-12-21', 'Medium', null],
  ["Check week's sales per account and plan next week", allAccounts, '2026-12-22', 'High', null],
];
