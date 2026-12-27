import 'data.dart';
import 'ims/store.dart';
import 'otp.dart' show mailService;

/// SKUs of [found] that the account does not have yet. Old ones are never
/// written again, so their links stay.
Map<String, String> newSkus(
    Map<String, String> found, Iterable<String> have) {
  final seen = {for (final k in have) k.trim().toLowerCase()};
  return {
    for (final e in found.entries)
      if (e.key.trim().isNotEmpty && seen.add(e.key.trim().toLowerCase()))
        e.key.trim(): e.value
  };
}

/// Adds the account's missing channel SKUs: from the SKUs seen in its orders
/// and, for Amazon and Flipkart, from the live listings. Returns a line to show.
Future<String> syncListings(String account) async {
  final found = <String, String>{};
  final orders =
      await col('orders').where('account', isEqualTo: account).get();
  for (final d in orders.docs) {
    final o = d.data();
    final sku = s(o['sku']).trim();
    final title = s(o['title']).isNotEmpty ? s(o['title']) : s(o['product']);
    if (sku.isNotEmpty && (found[sku] ?? '').isEmpty) found[sku] = title;
  }
  var note = 'taken from the SKUs in your orders';
  final amazon = account.startsWith('Amazon');
  if (amazon || account.startsWith('Flipkart')) {
    final r = await mailService({
      'action': amazon ? 'api_listings' : 'api_fk_listings',
      'account': account
    });
    if (r['ok'] == true) {
      for (final l in r['list'] as List) {
        found['${l['sku']}'] = '${l['title']}';
      }
      note = 'taken from your ${amazon ? 'Amazon' : 'Flipkart'} listings';
    } else {
      note = 'from orders only. ${amazon ? 'Amazon' : 'Flipkart'} said: '
          '${r['error']}';
    }
  }
  final map =
      await col('listingMap').where('account', isEqualTo: account).get();
  final add = newSkus(found, map.docs.map((d) => s(d.data()['sku'])));
  if (add.isNotEmpty) await saveListings(account, add);
  if (found.isEmpty) return 'No SKU found yet. $note';
  return '${add.length} new SKUs added ($note).';
}
