import 'ims/logic.dart';
import 'ims/order_logic.dart';

/// One order report picked for upload, before it is saved.
class PanelReport {
  PanelReport(this.file, this.platform, this.rows, this.skipped);
  final String file, platform;
  final List<OrderRow> rows;

  /// Rows that could not be read.
  final int skipped;

  /// The account it goes to. Empty until known.
  String account = '';
}

/// Which marketplace made the file, from its column names. '' = not sure.
String guessPlatform(List<List<List<String>>> sheets) {
  final heads = <String>{
    for (final sheet in sheets)
      for (final row in sheet.take(12))
        for (final cell in row) normKey(cell)
  };
  bool any(List<String> names) => names.any(heads.contains);
  if (any(['amazonorderid', 'asin', 'quantitypurchased'])) return 'Amazon';
  if (any(['suborderno', 'suborderid', 'reasonforcreditentry'])) {
    return 'Meesho';
  }
  if (any(['orderitemid', 'fsn'])) return 'Flipkart';
  if (any(['lineitemsku', 'fulfillmentstatus'])) return 'Shopify';
  return '';
}

/// The account a report most likely belongs to: the one of that marketplace
/// whose linked SKUs appear most in it. '' when two could be right.
String guessAccount(String platform, Iterable<OrderRow> rows,
    List<String> accounts, Map<String, Set<String>> skusOf) {
  final mine = platform.isEmpty
      ? accounts
      : [
          for (final a in accounts)
            if (a.toLowerCase().contains(platform.toLowerCase())) a
        ];
  if (mine.length == 1) return mine.single;
  var best = '';
  var top = 0, tie = false;
  for (final a in mine) {
    final known = skusOf[a] ?? const <String>{};
    final hits = rows.where((r) => known.contains(r.sku.toLowerCase())).length;
    if (hits > top) {
      best = a;
      top = hits;
      tie = false;
    } else if (hits == top) {
      tie = true;
    }
  }
  return tie ? '' : best;
}

PanelReport readReport(String file, List<List<List<String>>> sheets) {
  final (rows, errors) = readOrderFile(sheets);
  return PanelReport(file, guessPlatform(sheets), rows,
      rows.isEmpty ? 0 : errors.length);
}
