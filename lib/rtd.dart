import 'data.dart';
import 'otp.dart' show mailService;

/// A manifest means "ready to dispatch" on the marketplace panel.
class Rtd {
  /// Order IDs that may go on the manifest: marked ready on Flipkart, or of a
  /// marketplace that has no API, where it stays an app manifest.
  final ready = <String>{};

  /// Order IDs packed on Flipkart just now.
  final packed = <String>{};

  /// What to tell the person.
  final said = <String>[];

  /// Why an order is not ready: order ID -> words.
  final why = <String, String>{};
}

/// Marks these orders ready on the panel; [pack] accepts and packs them first.
/// Without [dispatch] they are only packed (which makes their label), and
/// [Rtd.ready] holds the packed ones.
Future<Rtd> readyOnPanel(List<Map<String, dynamic>> orders,
    {bool pack = false, bool dispatch = true}) async {
  final out = Rtd();
  if (orders.isEmpty) return out;
  final list = await mailService({'action': 'api_list'});
  final accounts = {
    if (list['ok'] == true)
      for (final a in list['list'] as List)
        if ((a as Map)['portal'] == 'Flipkart') '${a['account']}'
  };
  var byHand = 0;
  final mine = <String, Set<String>>{};
  for (final o in orders) {
    final id = s(o['orderId']), account = s(o['account']);
    if (accounts.contains(account)) {
      mine.putIfAbsent(account, () => {}).add(id);
    } else if (account.startsWith('Flipkart')) {
      out.why[id] =
          list['ok'] == true ? 'No Flipkart API' : '${list['error']}';
    } else {
      out.ready.add(id);
      byHand++;
    }
  }
  for (final e in mine.entries) {
    final all = e.value.toList();
    for (var i = 0; i < all.length; i += 50) {
      final part = all.skip(i).take(50).toList();
      Future<Map<String, dynamic>> ask(String action) => mailService(
          {'action': action, 'account': e.key, 'orderIds': part});
      var refused = <String>[];
      if (pack) {
        final r = await ask('api_fk_pack');
        if (r['ok'] == true) {
          out.packed.addAll([for (final x in r['orderIds'] as List) '$x']);
          refused = [for (final x in (r['failed'] as List?) ?? const []) '$x'];
        } else if (r['error'] != 'No shipment chosen.') {
          refused = ['${r['error']}'];
        }
      }
      if (!dispatch) {
        out.ready.addAll(part.where(out.packed.contains));
        for (final id in part) {
          if (!out.ready.contains(id)) {
            out.why[id] =
                refused.isEmpty ? 'Flipkart did not pack it' : refused.first;
          }
        }
        out.said.addAll({for (final x in refused) '${e.key}: $x'});
        continue;
      }
      var r = await ask('api_fk_dispatch');
      // Flipkart takes a few seconds to finish packing.
      for (var t = 0; pack && r['ok'] != true && t < 3; t++) {
        await Future<void>.delayed(const Duration(seconds: 8));
        r = await ask('api_fk_dispatch');
      }
      if (r['ok'] == true) {
        out.ready
            .addAll([for (final x in (r['orderIds'] as List?) ?? const []) '$x']);
        refused.addAll(
            [for (final x in (r['failed'] as List?) ?? const []) '$x']);
      } else {
        refused.add('${r['error']}');
      }
      for (final id in part) {
        if (!out.ready.contains(id)) {
          out.why[id] = refused.isEmpty
              ? 'Flipkart did not mark it ready'
              : refused.first;
        }
      }
      out.said.addAll({for (final x in refused) '${e.key}: $x'});
    }
  }
  final done = mine.values.expand((x) => x).where(out.ready.contains).length;
  if (done > 0) {
    out.said.insert(
        0,
        dispatch
            ? '$done orders ready to dispatch on Flipkart'
            : '$done orders packed on Flipkart, labels ready to download');
  }
  if (byHand > 0) {
    out.said.add('$byHand Amazon/Meesho orders: added to the manifest here '
        'only. Mark them ready on their own panel.');
  }
  for (final e in out.why.entries) {
    if (!out.said.any((x) => x.contains(e.value))) {
      out.said.add('${e.key}: ${e.value}');
    }
  }
  return out;
}
