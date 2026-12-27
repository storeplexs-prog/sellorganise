/// Rules for automatic stock and order files. Plain Dart, covered by tests.
library;

import 'logic.dart';

/// What an order needs doing to the stock. [done] is what was already done:
/// '' nothing, 'out' taken from stock, 'in' came back, 'skip' not counted.
/// Returns 'out', 'in', 'damage' (move a restocked return to unsellable)
/// or null.
/// A new order takes its stock at once. An upcoming one only blocks it.
/// Returns, and cancelled orders whose label was downloaded or that had left
/// ([packed]), come back through Putaway; any other cancelled one, ready to
/// ship or not, comes back by itself.
String? stockStep(String status, String done,
    {bool damaged = false,
    bool upcoming = false,
    bool packed = false,
    bool putaway = false}) {
  const leaves = {'Pending', 'Ready to ship', 'Shipped', 'Delivered'};
  const comesBack = {'RTO', 'Customer return', 'Cancelled'};
  final takes = leaves.contains(status) && !(status == 'Pending' && upcoming);
  if (done == '' && takes) return 'out';
  // Came back by mistake (or cancel undone) and then left again.
  if (done == 'in' && !damaged && takes) return 'out';
  // A parcel that left, or was made up, is added when its putaway is completed.
  if (done == 'out' &&
      comesBack.contains(status) &&
      !putaway &&
      (status != 'Cancelled' || packed)) {
    return null;
  }
  if (done == 'out' && comesBack.contains(status)) return 'in';
  if (done == 'in' && damaged) return 'damage';
  return null;
}

/// Whether the parcel is out of the shelf for good: its label was downloaded
/// at least once, or it had already been shipped. Ready to ship alone is not
/// enough: a label nobody downloaded was never stuck on a parcel.
bool isPacked(Map<String, dynamic> o) =>
    o['labelAt'] != null || o['left'] == true || o['tDispatched'] != null;

/// The marketplace's own order: its status follows the panel, never a button.
bool fromApi(Map<String, dynamic> o) => '${o['shipmentId'] ?? ''}'.isNotEmpty;

/// Marketplace wording -> our order status. Null = leave as it is.
String? mapStatus(String t) {
  final k = normKey(t);
  if (k.isEmpty) return null;
  if (k.contains('rto')) return 'RTO';
  if (k.contains('return')) return 'Customer return';
  if (k.contains('cancel')) return 'Cancelled';
  // "Unshipped" has "shipped" in it, but the parcel is still here.
  if (const ['unshipped', 'notshipped', 'notyetshipped', 'tobeshipped', 'yettoship', 'awaiting']
      .any(k.contains)) {
    return 'Pending';
  }
  if (k.contains('readytoship') || k.contains('readytodispatch') || k == 'packed') {
    return 'Ready to ship';
  }
  if (k.contains('outfordeliver')) return 'Shipped';
  if (k.contains('fail') || k.contains('undeliver') || k.contains('notdeliver')) {
    return null;
  }
  if (k.contains('deliver')) return 'Delivered';
  if (k.contains('shipped') || k.contains('intransit') || k.contains('dispatched')) {
    return 'Shipped';
  }
  if (k.contains('pending') || k.contains('approved') || k == 'new' || k == 'unshipped') {
    return 'Pending';
  }
  return null;
}

class OrderRow {
  const OrderRow(this.orderId, this.sku, this.qty,
      {this.amount,
      this.date,
      this.status,
      this.itemId = '',
      this.more = const {}});

  /// payment, state, pincode and courier, when the file has them.
  final Map<String, String> more;
  final String orderId, sku;

  /// Flipkart and Amazon also number each item of an order.
  final String itemId;
  final num qty;
  final num? amount;
  final String? date, status;
}

const _idCols = [
  'suborderno', 'suborderid', 'orderid', 'amazonorderid', 'ordernumber',
  'orderno', 'orderitemid', 'name'
];
const _skuCols = ['sku', 'suppliersku', 'sellersku', 'skuid', 'lineitemsku'];
const _qtyNames = ['quantity', 'qty', 'lineitemquantity', 'quantitypurchased'];
const _amountCols = [
  'amount', 'sellingprice', 'itemprice', 'total', 'invoiceamount',
  'supplierdiscountedpriceinclgstandcommision', 'supplierlistedpriceinclgstcommission'
];
const _dateCols = ['orderdate', 'purchasedate', 'orderedon', 'createdat', 'date'];
const _statusCols = [
  'status', 'orderstatus', 'orderitemstatus', 'reasonforcreditentry',
  'fulfillmentstatus'
];

const Map<String, List<String>> _moreCols = {
  'payment': ['paymenttype', 'paymentmode', 'paymentmethod'],
  'state': [
    'shipstate', 'customerstate', 'deliverystate', 'buyerstate',
    'shippingprovince'
  ],
  'pincode': ['shippostalcode', 'pincode', 'shippingzip', 'postalcode'],
  'courier': ['courier', 'courierpartner', 'logisticspartner', 'carriername'],
  'tracking': ['trackingid', 'awb', 'awbnumber', 'awbno', 'trackingnumber'],
  'shipBy': [
    'dispatchbydate', 'shipbydate', 'dispatchsladate', 'latestshipdate'
  ],
};

/// 2026-12-24, 24-12-2026 or 24/12/2026 (with or without time) -> 2026-12-24.
String? sheetDate(String t) {
  final a = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(t.trim());
  final b = RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})').firstMatch(t.trim());
  String two(String v) => v.padLeft(2, '0');
  if (a != null) return '${a[1]}-${two(a[2]!)}-${two(a[3]!)}';
  if (b != null) return '${b[3]}-${two(b[2]!)}-${two(b[1]!)}';
  return null;
}

/// Reads a marketplace order / return file.
(List<OrderRow>, List<String>) readOrderSheet(List<List<String>> data) {
  final t = SheetTable.find(data, _idCols.sublist(0, 7));
  if (t == null) return (const [], ['No "Order ID" column found']);
  final out = <OrderRow>[];
  final errors = <String>[];
  for (final (row, cells) in t.rows) {
    String clean(String v) => v.replaceAll(RegExp('[\'"]'), '').trim();
    final id = clean(t.cell(cells, _idCols));
    if (id.isEmpty) {
      errors.add('Row $row: no order ID');
      continue;
    }
    final q = parseNum(t.cell(cells, _qtyNames)) ?? 1;
    out.add(OrderRow(id, cleanSku(t.cell(cells, _skuCols)), q > 0 ? q : 1,
        itemId: clean(t.cell(cells, const ['orderitemid'])),
        amount: parseNum(t.cell(cells, _amountCols)),
        date: sheetDate(t.cell(cells, _dateCols)),
        status: mapStatus(t.cell(cells, _statusCols)),
        more: {
          for (final e in _moreCols.entries)
            if (t.cell(cells, e.value).isNotEmpty)
              e.key: e.key == 'shipBy'
                  ? sheetDate(t.cell(cells, e.value)) ??
                      t.cell(cells, e.value).trim()
                  : t.cell(cells, e.value).trim()
        }));
  }
  return (out, errors);
}

/// The order sheet of a file. Reports often start with a help sheet.
(List<OrderRow>, List<String>) readOrderFile(List<List<List<String>>> sheets) {
  (List<OrderRow>, List<String>)? best;
  var score = -1;
  for (final data in sheets) {
    final got = readOrderSheet(data);
    final withSku = got.$1.where((r) => r.sku.isNotEmpty).length;
    final mine = withSku * 100000 + got.$1.length;
    if (mine > score) {
      best = got;
      score = mine;
    }
  }
  return best ?? (const <OrderRow>[], const ['No "Order ID" column found']);
}
