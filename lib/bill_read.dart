/// Takes the details of a bill or a payment screenshot out of the text read
/// from its photo. Anything not clear is left out: a wrong guess is worse
/// than an empty box.
library;

import 'expense_logic.dart';

final _gstin =
    RegExp(r'\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z](?![0-9A-Z])');
final _money = RegExp(r'\d[\d,]*(?:\.\d{1,2})?');
const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun',
  'jul', 'aug', 'sep', 'oct', 'nov', 'dec' //
];

/// The last amount written on a line, not counting a rate like "9%".
num? _amount(String line) {
  final found =
      _money.allMatches(line.replaceAll(RegExp(r'\d+(\.\d+)?\s*%'), ' '));
  if (found.isEmpty) return null;
  return num.tryParse(found.last[0]!.replaceAll(',', ''));
}

String? _date(String text, DateTime now) {
  int day, month, year;
  var m = RegExp(r'\b(\d{1,2})[-/. ](\d{1,2})[-/. ](\d{4}|\d{2})\b')
      .firstMatch(text);
  if (m != null) {
    day = int.parse(m[1]!);
    month = int.parse(m[2]!);
    year = int.parse(m[3]!);
  } else {
    m = RegExp(r'\b(\d{1,2})[-/. ]*([A-Za-z]{3})[A-Za-z]*[-/., ]*(\d{4}|\d{2})\b')
        .firstMatch(text);
    if (m == null) return null;
    day = int.parse(m[1]!);
    month = _months.indexOf(m[2]!.toLowerCase()) + 1;
    year = int.parse(m[3]!);
  }
  if (year < 100) year += 2000;
  if (month < 1 || month > 12) return null;
  final d = DateTime(year, month, day);
  if (d.day != day || d.isAfter(now) || year < 2017) return null;
  return '$year-${'$month'.padLeft(2, '0')}-${'$day'.padLeft(2, '0')}';
}

/// Supplier GSTIN, invoice number and date, tax and total from a bill.
/// [myGstin] is this company's own number, printed there as the buyer.
Map<String, Object> readBill(String text,
    {String myGstin = '', DateTime? now}) {
  final today = now ?? DateTime.now();
  final lines = [
    for (final l in text.split('\n'))
      if (l.trim().isNotEmpty) l.trim()
  ];
  final found = <String, Object>{};

  final mine = myGstin.trim().toUpperCase();
  final numbers = <String>{
    for (final l in lines)
      for (final m in _gstin.allMatches(l.toUpperCase())) m[0]!
  };
  if (mine.isNotEmpty && numbers.remove(mine)) found['myGstin'] = true;
  // Two other numbers: not clear which one is the seller's.
  if (numbers.length == 1) found['gstin'] = numbers.first;

  final no = RegExp(
      r'(?:invoice|bill|inv)\s*(?:no\b|number\b|num\b|#)\s*[.:#-]*\s*([A-Z0-9][A-Z0-9/-]{0,24})',
      caseSensitive: false);
  for (final l in lines) {
    final v = no.firstMatch(l)?[1];
    if (v != null && RegExp(r'\d').hasMatch(v)) {
      found['invoiceNo'] = v;
      break;
    }
  }

  // The line that says it is the date of the bill, or the only date there is.
  final dated = [
    for (final l in lines)
      if (RegExp(r'\bdate', caseSensitive: false).hasMatch(l) &&
          !RegExp(r'due|order|deliver|ack', caseSensitive: false).hasMatch(l))
        if (_date(l, today) case final d?) d
  ];
  final dates = dated.isNotEmpty
      ? dated.take(1).toSet()
      : {
          for (final l in lines)
            if (_date(l, today) case final d?) d
        };
  if (dates.length == 1) found['invoiceDate'] = dates.first;

  Set<num> on(String pattern, {String? not}) => {
        for (final l in lines)
          if (RegExp(pattern, caseSensitive: false).hasMatch(l) &&
              (not == null ||
                  !RegExp(not, caseSensitive: false).hasMatch(l)))
            if (_amount(l) case final a? when a > 0) a
      };

  var totals = on(
      r'grand\s*total|invoice\s*(total|value|amount)|amount\s*payable|net\s*(amount|payable)|total\s*amount',
      not: r'tax|words');
  if (totals.isEmpty) {
    totals = on(r'\btotal\b',
        not: r'sub|tax|gst|qty|quantity|item|words|saving|discount');
  }
  if (totals.length == 1) found['total'] = totals.first;

  // Tax boxes are filled only if they add up to the total.
  final total = found['total'] as num?;
  final taxable = on(r'taxable|sub\s*-?\s*total');
  num tax(String name) {
    final got = on('\\b$name\\b', not: r'taxable|total|gstin');
    return got.length == 1 ? got.first : 0;
  }

  if (total != null && taxable.length == 1) {
    final c = tax('cgst'), s = tax('sgst'), i = tax('igst');
    final off = paise(total) - paise(taxable.first + c + s + i);
    if (c + s + i > 0 && off.abs() < 100) {
      found['taxable'] = taxable.first;
      if (c > 0) found['cgst'] = c;
      if (s > 0) found['sgst'] = s;
      if (i > 0) found['igst'] = i;
      if (off != 0) found['roundOff'] = off / 100;
    }
  }
  return found;
}

/// The UTR or reference number on a UPI or bank payment screenshot.
String? readUtr(String text) {
  final label = RegExp(
      r'utr|upi\s*(ref|transaction)|ref(erence)?\.?\s*(no|number|id)|rrn|transaction\s*id',
      caseSensitive: false);
  final number = RegExp(
      r'(?<![A-Z0-9])(\d{12}|[A-Z]{4}[A-Z0-9]\d{11,17})(?![A-Z0-9])');
  final lines = text.split('\n');
  final near = <String>{}, all = <String>{};
  for (var i = 0; i < lines.length; i++) {
    for (final m in number.allMatches(lines[i])) {
      all.add(m[0]!);
      // The name of the number is on its line or just above it.
      if (label.hasMatch(lines[i]) ||
          (i > 0 && label.hasMatch(lines[i - 1]))) {
        near.add(m[0]!);
      }
    }
  }
  if (near.length == 1) return near.first;
  return near.isEmpty && all.length == 1 ? all.first : null;
}
