import 'package:cloud_firestore/cloud_firestore.dart';

import 'data.dart';

/// Seller panel for an account (by its name).
class PanelInfo {
  const PanelInfo(this.channel, this.home, {this.canAnalyse = false});
  final String channel;
  final String home;
  final bool canAnalyse;
}

PanelInfo panelFor(String account) {
  final a = account.toLowerCase();
  if (a.contains('meesho')) {
    return const PanelInfo('Meesho', 'https://supplier.meesho.com/',
        canAnalyse: true);
  }
  if (a.contains('flipkart')) {
    return const PanelInfo('Flipkart', 'https://seller.flipkart.com/');
  }
  if (a.contains('amazon')) {
    return const PanelInfo('Amazon', 'https://sellercentral.amazon.in/');
  }
  if (a.contains('etsy')) {
    return const PanelInfo('Etsy', 'https://www.etsy.com/your/shops/me/dashboard');
  }
  if (a.contains('shopify')) {
    return const PanelInfo('Shopify', 'https://admin.shopify.com/');
  }
  return const PanelInfo('Other', 'https://www.google.com/');
}

/// Desktop Chrome look, so panels show their full desktop pages.
const String desktopUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// Reads "₹3.66K", "– ₹1,261.18", "₹41,685" as numbers (negative for –).
num money(dynamic v) {
  if (v == null) return 0;
  var t = '$v'.trim();
  final neg = t.contains('–') || t.startsWith('-');
  t = t.replaceAll(RegExp(r'[₹,\s–-]'), '');
  var mult = 1.0;
  if (t.endsWith('K')) {
    mult = 1000;
    t = t.substring(0, t.length - 1);
  } else if (t.endsWith('L')) {
    mult = 100000;
    t = t.substring(0, t.length - 1);
  } else if (t.endsWith('Cr')) {
    mult = 10000000;
    t = t.substring(0, t.length - 2);
  }
  final x = (num.tryParse(t) ?? 0) * mult;
  return neg ? -x : x;
}

/// One step of an analysis: open [path] (with {sid}), run [js] (an async
/// function body that returns a JSON-able object).
class SyncStep {
  const SyncStep(this.label, this.path, this.js);
  final String label;
  final String path;
  final String js;
}

const String _jsHelpers = r'''
const sleep = ms => new Promise(r => setTimeout(r, ms));
const text = () => (document.querySelector('main') || document.body).innerText || '';
async function waitFor(mark, tries = 40) {
  for (let i = 0; i < tries; i++) {
    if (text().includes(mark)) return true;
    await sleep(600);
  }
  return false;
}
async function scrollAll() {
  for (let i = 0; i < 6; i++) {
    document.querySelectorAll('*').forEach(e => {
      if (e.scrollHeight > e.clientHeight + 50) e.scrollTop = e.scrollHeight;
    });
    window.scrollTo(0, document.body.scrollHeight);
    await sleep(900);
  }
}
function grab(re) { const m = text().match(re); return m ? m[1].trim() : null; }
''';

/// Meesho supplier panel: the steps that read everything.
const List<SyncStep> meeshoSteps = [
  SyncStep('Supplier', '/', r'''
for (let i = 0; i < 40; i++) {
  const m = location.pathname.match(/\/panel\/v3\/new\/[^/]+\/([^/]+)\//);
  if (m) {
    await sleep(1500);
    const side = (document.querySelector('nav, aside') || document.body).innerText.split('\n').map(s => s.trim()).filter(Boolean);
    return { sid: m[1], supplier: side[0] || '' };
  }
  await sleep(600);
}
return { login: false };
'''),
  SyncStep('Pending orders', '/panel/v3/new/fulfillment/{sid}/orders/pending', r'''
await waitFor('Order ID') || await waitFor('Pending');
await scrollAll();
const label = grab(/Pending \((\d+)\)/);
return { pending: label ? +label : (text().match(/Order ID:/g) || []).length };
'''),
  SyncStep('Ready to ship', '/panel/v3/new/fulfillment/{sid}/orders/ready-to-ship', r'''
await waitFor('Order ID', 15);
await scrollAll();
return { readyToShip: (text().match(/Order ID:/g) || []).length };
'''),
  SyncStep('Shipped', '/panel/v3/new/fulfillment/{sid}/orders/shipped', r'''
await waitFor('Order ID', 15);
await scrollAll();
return { shipped: (text().match(/Order ID:/g) || []).length };
'''),
  SyncStep('Cancelled', '/panel/v3/new/fulfillment/{sid}/orders/cancelled', r'''
await waitFor('Order ID', 15);
await scrollAll();
return { cancelled: (text().match(/Order ID:/g) || []).length };
'''),
  SyncStep('Returns on the way', '/panel/v3/new/fulfillment/{sid}/returns/returnTracking-intransit', r'''
await waitFor('Suborder ID', 20);
await scrollAll();
const t = text();
const fees = [...t.matchAll(/(?:quality|product|issues|size|color|accessory|defective|damaged|N\/A)[^\n]*\n+\s*(₹\s?[\d,.]+)/g)].map(m => m[1]);
return {
  customerReturns: (t.match(/Customer Return\n/g) || []).length,
  rto: (t.match(/Courier Return \(RTO\)/g) || []).length,
  returnFees: fees,
};
'''),
  SyncStep('Upcoming payments', '/panel/v3/new/payouts/{sid}/payments/due-payment', r'''
await waitFor('Total Amount');
const g = l => grab(new RegExp(l + '\\s*\\n+\\s*([–-]?\\s?₹\\s?[\\d,.]+)'));
return {
  upcomingOrderAmount: g('Total Net Order Amount'),
  upcomingRecovery: g('Total Net Platform Recovery'),
  upcomingNet: g('Total Amount'),
};
'''),
  SyncStep('Received payments', '/panel/v3/new/payouts/{sid}/payments', r'''
await waitFor('Completed Payments');
return {
  next7: grab(/Next 7 days \((₹[^)]+)\)/),
  paid30: grab(/Last 30 days \((₹[^)]+)\)/),
};
'''),
  SyncStep('Sales dashboard', '/panel/v3/new/insights/{sid}/business-dashboard', r'''
await waitFor('Total Sales');
await sleep(3000);
return {
  period: grab(/Business Overview\s*\n+\s*([^\n]+)/),
  dashOrders: grab(/Total Orders\s*\n+\s*([\d,]+)/),
  dashSales: grab(/Total Sales\s*\n+\s*(₹[\d,.]+)/),
};
'''),
];

String jsFor(SyncStep s) => '$_jsHelpers\n${s.js}';

/// Saves a finished analysis for [account].
Future<void> saveSync(String account, Map<String, dynamic> r) async {
  num fees = 0;
  final f = r['returnFees'];
  if (f is List) {
    for (final x in f) {
      fees += money(x).abs();
    }
  }
  await col('panelSync').doc(account).set({
    'account': account,
    'syncedAt': FieldValue.serverTimestamp(),
    'supplier': s(r['supplier']),
    'pending': n(r['pending']),
    'readyToShip': n(r['readyToShip']),
    'shipped': n(r['shipped']),
    'cancelled': n(r['cancelled']),
    'customerReturns': n(r['customerReturns']),
    'rto': n(r['rto']),
    'returnFees': fees,
    'upcomingOrderAmount': money(r['upcomingOrderAmount']),
    'upcomingRecovery': money(r['upcomingRecovery']),
    'upcomingNet': money(r['upcomingNet']),
    'next7': money(r['next7']),
    'paid30': money(r['paid30']),
    'period': s(r['period']),
    'dashOrders': money(r['dashOrders']),
    'dashSales': money(r['dashSales']),
  });
}
