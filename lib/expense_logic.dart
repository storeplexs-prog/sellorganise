/// Rules for Purchases & Expenses (Kharcha & Bills). Plain Dart, covered by
/// tests. An entry is one bill with any number of payments.
library;

const String stockType = 'Stock Purchase';
const String packagingType = 'Packaging';
const String otherType = 'Other Expense';
const List<String> expenseTypes = [stockType, packagingType, otherType];

const List<String> expenseCategories = [
  'Courier', 'Ads', 'Rent', 'Salary', 'Electricity', 'Software', 'Travel',
  'Repair', 'Misc'
];

const String gstBill = 'GST Bill';
const String cashBill = 'Without GST / Cash purchase';

/// Credit (udhaar) is not a payment: it is the part still to be paid.
const List<String> payModes = [
  'Cash', 'UPI', 'Bank Transfer', 'Card', 'Cheque'
];

/// These leave a reference or UTR number.
const Set<String> refModes = {'UPI', 'Bank Transfer', 'Card', 'Cheque'};

num _n(Object? v) => v is num ? v : num.tryParse('${v ?? ''}'.trim()) ?? 0;
String _s(Object? v) => '${v ?? ''}'.trim();

/// What a file really is, by its first bytes: JPG, PNG or PDF. Null otherwise.
String? fileType(List<int> b) {
  if (b.length < 8) return null;
  if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'image/jpeg';
  if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
    return 'image/png';
  }
  if (b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46) {
    return 'application/pdf';
  }
  return null;
}

/// The longest side of a saved photo, in pixels: small to upload, and the
/// print on a bill stays readable.
const int photoSide = 1600;

/// Largest file that can be kept (storage.rules has the same number).
const int maxFileBytes = 5 * 1024 * 1024;

/// Where a file is kept: under the person who made the entry, so that staff
/// can open only their own (storage.rules).
String filePath(String owner, String entry, String id, String name) {
  var safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
  if (safe.length > 60) safe = safe.substring(safe.length - 60);
  return 'purchases/$owner/$entry/$id-$safe';
}

List<Map<String, dynamic>> filesOf(Object? list) => [
      for (final f in (list as List? ?? const []))
        Map<String, dynamic>.from(f as Map)
    ];

bool billMissing(Map<String, dynamic> e) =>
    e['cancelled'] != true &&
    filesOf(e['bills']).isEmpty &&
    _s(e['noBillReason']).isEmpty;

/// A UPI, bank, card or cheque payment with no screenshot.
bool proofMissing(Map<String, dynamic> e) =>
    e['cancelled'] != true &&
    paymentsOf(e).any(
        (p) => refModes.contains(p['mode']) && filesOf(p['proofs']).isEmpty);

/// Money compared to the paisa.
int paise(Object? v) => (_n(v) * 100).round();

/// The 15 characters of a GSTIN: state, PAN, entity, "Z", check character.
bool gstinOk(String t) =>
    RegExp(r'^\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z]$')
        .hasMatch(t.trim().toUpperCase());

List<Map<String, dynamic>> paymentsOf(Map<String, dynamic> e) => [
      for (final p in (e['payments'] as List? ?? const []))
        Map<String, dynamic>.from(p as Map)
    ];

num paidOf(Map<String, dynamic> e) =>
    paymentsOf(e).fold<int>(0, (a, p) => a + paise(p['amount'])) / 100;

num balanceOf(Map<String, dynamic> e) =>
    (paise(e['total']) - paise(paidOf(e))) / 100;

String payStatus(Map<String, dynamic> e) => balanceOf(e) <= 0
    ? 'Paid'
    : paidOf(e) > 0
        ? 'Partly Paid'
        : 'Unpaid';

num gstOf(Map<String, dynamic> e) => e['billType'] == gstBill
    ? (paise(e['cgst']) + paise(e['sgst']) + paise(e['igst'])) / 100
    : 0;

/// What is wrong with an entry, in words for the person. Empty = can be saved.
/// [billFiles] counts files chosen but not uploaded yet.
List<String> expenseProblems(Map<String, dynamic> e, {int billFiles = 0}) {
  final out = <String>[];
  if (!expenseTypes.contains(e['type'])) out.add('Choose the type.');
  if (_s(e['date']).isEmpty) out.add('Choose the date.');
  if (paise(e['total']) <= 0) out.add('Enter the total amount.');
  if (e['type'] == otherType && _s(e['category']).isEmpty) {
    out.add('Choose a category.');
  }
  if (e['type'] == stockType || e['type'] == packagingType) {
    final items = e['items'] as List? ?? const [];
    if (items.isEmpty) out.add('Add at least one item.');
    for (final x in items) {
      final i = x as Map;
      if (_s(i['name']).isEmpty || _n(i['qty']) <= 0 || _n(i['rate']) < 0) {
        out.add('Every item needs a name, a quantity and a rate.');
        break;
      }
    }
  }
  if (e['billType'] == gstBill) {
    if (!gstinOk(_s(e['gstin']))) out.add('Supplier GSTIN is not correct.');
    if (_s(e['invoiceNo']).isEmpty) out.add('Enter the invoice number.');
    if (_s(e['invoiceDate']).isEmpty) out.add('Choose the invoice date.');
    if (paise(e['taxable']) <= 0) out.add('Enter the taxable amount.');
    final local = paise(e['cgst']) + paise(e['sgst']);
    if (local > 0 && paise(e['igst']) > 0) {
      out.add('Use CGST + SGST or IGST, not both.');
    }
    if (paise(e['roundOff']).abs() > 100) {
      out.add('Round-off can be at most 1 rupee.');
    }
    final sum = paise(e['taxable']) +
        local +
        paise(e['igst']) +
        paise(e['roundOff']);
    if (sum != paise(e['total'])) {
      out.add('Taxable + tax + round-off is ${(sum / 100).toStringAsFixed(2)}, '
          'but the total is ${(paise(e['total']) / 100).toStringAsFixed(2)}.');
    }
  }
  if (e['billType'] == cashBill &&
      billFiles == 0 &&
      filesOf(e['bills']).isEmpty &&
      _s(e['noBillReason']).isEmpty) {
    out.add('No bill photo: write a short reason.');
  }
  for (final p in paymentsOf(e)) {
    if (paise(p['amount']) <= 0) out.add('A payment has no amount.');
    if (_s(p['date']).isEmpty) out.add('A payment has no date.');
    if (!payModes.contains(p['mode'])) out.add('Choose how it was paid.');
    if (refModes.contains(p['mode']) && _s(p['ref']).isEmpty) {
      out.add('Enter the reference / UTR number for ${p['mode']}.');
    }
  }
  if (paise(paidOf(e)) > paise(e['total']) && paise(e['total']) > 0) {
    out.add('Payments are more than the total.');
  }
  if (balanceOf(e) > 0 && _s(e['dueDate']).isEmpty) {
    out.add('Choose the due date for the unpaid amount.');
  }
  return out;
}

/// Why [e] looks like an entry already saved, or null.
String? duplicateOf(
    Map<String, dynamic> e, Iterable<(String, Map<String, dynamic>)> others,
    {String id = ''}) {
  String low(Object? v) => _s(v).toLowerCase();
  final utrs = {
    for (final p in paymentsOf(e))
      if (_s(p['ref']).isNotEmpty) low(p['ref'])
  };
  for (final (other, o) in others) {
    if (other == id || o['cancelled'] == true) continue;
    if (_s(e['invoiceNo']).isNotEmpty &&
        low(e['supplier']) == low(o['supplier']) &&
        low(e['invoiceNo']) == low(o['invoiceNo'])) {
      return 'Invoice ${_s(e['invoiceNo'])} from ${_s(o['supplier'])} is '
          'already saved (${_s(o['date'])}).';
    }
    for (final p in paymentsOf(o)) {
      if (utrs.contains(low(p['ref']))) {
        return 'Reference ${_s(p['ref'])} is already on another entry '
            '(${_s(o['date'])}).';
      }
    }
  }
  return null;
}

/// Totals of one month ('2026-12'). Cancelled entries are left out.
/// [due] is what is still owed per supplier, over all months.
({
  num stock,
  num packaging,
  num other,
  num gst,
  num cash,
  num online,
  Map<String, num> due
}) monthTotals(Iterable<Map<String, dynamic>> entries, String month) {
  var stock = 0, packaging = 0, other = 0, gst = 0, cash = 0, online = 0;
  final due = <String, int>{};
  for (final e in entries) {
    if (e['cancelled'] == true) continue;
    final owed = paise(balanceOf(e));
    if (owed > 0) {
      final who = _s(e['supplier']).isEmpty ? 'No supplier' : _s(e['supplier']);
      due[who] = (due[who] ?? 0) + owed;
    }
    for (final p in paymentsOf(e)) {
      if (!_s(p['date']).startsWith(month)) continue;
      if (p['mode'] == 'Cash') {
        cash += paise(p['amount']);
      } else {
        online += paise(p['amount']);
      }
    }
    if (!_s(e['date']).startsWith(month)) continue;
    final total = paise(e['total']);
    if (e['type'] == stockType) stock += total;
    if (e['type'] == packagingType) packaging += total;
    if (e['type'] == otherType) other += total;
    gst += paise(gstOf(e));
  }
  return (
    stock: stock / 100,
    packaging: packaging / 100,
    other: other / 100,
    gst: gst / 100,
    cash: cash / 100,
    online: online / 100,
    due: {for (final d in due.entries) d.key: d.value / 100}
  );
}

/// Still to pay, and due within [days] of [today] (or already late).
bool dueSoon(Map<String, dynamic> e, DateTime today, {int days = 3}) {
  final due = DateTime.tryParse(_s(e['dueDate']));
  return e['cancelled'] != true &&
      balanceOf(e) > 0 &&
      due != null &&
      !due.isAfter(DateTime(today.year, today.month, today.day + days));
}

const List<String> expenseHeader = [
  'Date', 'Type', 'Category', 'Supplier', 'Items', 'Bill', 'GSTIN',
  'Invoice No', 'Invoice date', 'Taxable', 'CGST', 'SGST', 'IGST',
  'Round-off', 'Total', 'Paid', 'Balance', 'Status', 'Due date', 'Payments',
  'Note', 'Entered by', 'Cancelled'
];

List<Object?> expenseRow(Map<String, dynamic> e) => [
      e['date'], e['type'], e['category'], e['supplier'],
      [
        for (final x in (e['items'] as List? ?? const []))
          '${(x as Map)['name']} x ${x['qty']} @ ${x['rate']}'
      ].join('; '),
      e['billType'], e['gstin'], e['invoiceNo'], e['invoiceDate'],
      e['taxable'], e['cgst'], e['sgst'], e['igst'], e['roundOff'], e['total'],
      paidOf(e), balanceOf(e), payStatus(e), e['dueDate'],
      [
        for (final p in paymentsOf(e))
          '${p['date']} ${p['mode']} ${p['amount']} ${_s(p['ref'])}'.trim()
      ].join('; '),
      e['note'], e['by'],
      e['cancelled'] == true ? _s(e['cancelReason']) : '',
    ];

/// '2026-12' from a sales entry's period ("Dec 2026", "December 2026",
/// "2026-12"). Null if it is not one month.
String? monthOfPeriod(String period) {
  final t = period.trim().toLowerCase();
  if (RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(t)) return t;
  final m = RegExp(r'^([a-z]{3,9})[ ,-]+(\d{4})$').firstMatch(t);
  if (m == null) return null;
  const names = [
    'january', 'february', 'march', 'april', 'may', 'june', 'july',
    'august', 'september', 'october', 'november', 'december' //
  ];
  final i = names.indexWhere((x) => x.startsWith(m[1]!));
  return i < 0 ? null : '${m[2]}-${'${i + 1}'.padLeft(2, '0')}';
}

/// The month's kharcha that comes out of profit. Stock bought is not one of
/// them: it is the product cost of what gets sold. A kind already taken off
/// in the sales entries ([inSales]: 'Ads', 'Courier', 'Packaging') is left
/// out, so nothing is counted twice. With GST credit, a bill carrying your
/// GSTIN counts without its GST.
({num counted, Map<String, num> skipped}) kharchaForPnl(
    Iterable<Map<String, dynamic>> entries, String month,
    {bool gstCredit = false, Set<String> inSales = const {}}) {
  var counted = 0;
  final skipped = <String, int>{};
  for (final e in entries) {
    if (e['cancelled'] == true || !_s(e['date']).startsWith(month)) continue;
    if (e['type'] != packagingType && e['type'] != otherType) continue;
    final kind =
        e['type'] == packagingType ? packagingType : _s(e['category']);
    var cost = paise(e['total']);
    if (gstCredit && e['myGstin'] == true) cost -= paise(gstOf(e));
    if (inSales.contains(kind)) {
      skipped[kind] = (skipped[kind] ?? 0) + cost;
    } else {
      counted += cost;
    }
  }
  return (
    counted: counted / 100,
    skipped: {for (final s in skipped.entries) s.key: s.value / 100}
  );
}
