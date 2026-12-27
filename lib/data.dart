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

/// Runs at every start. A new company starts empty: it adds its own accounts.
Future<void> seedIfEmpty() async {
  await fixAccountNames();
}
