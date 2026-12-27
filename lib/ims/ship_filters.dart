/// The "More filters" rules of the Shipments page. Plain Dart, covered by
/// tests. A filter that is ticked but left empty lets everything through.
library;

/// Filters where several values can be ticked.
const multiFilters = [
  'Channel name', 'Master SKU', 'Product category', 'Courier partner',
  'State name', 'Picklist'
];

/// Every filter, in the order the panel lists them.
const shipFilterNames = [
  'Channel name', 'Master SKU', 'Product category', 'Quantity', 'Fulfil by',
  'Replacement order', 'Order date', 'Payment mode', 'SLA criteria',
  'State name', 'Buyer pincode', 'Courier partner', 'Picklist'
];

const slaHours = [2, 4, 12, 16];
const qtyWays = ['Equal to', 'Greater than', 'Less than'];

/// From one day to another, both included, as yyyy-mm-dd.
class Days {
  const Days(this.from, this.to);
  final String from, to;
  bool has(String day) {
    if (day.length < 10) return false;
    final d = day.substring(0, 10);
    return d.compareTo(from) >= 0 && d.compareTo(to) <= 0;
  }
}

/// The latest time to hand over; a day alone means the end of that day.
DateTime? deadline(String shipBy) {
  final t = DateTime.tryParse(shipBy.trim());
  if (t == null) return null;
  return shipBy.trim().length <= 10
      ? DateTime(t.year, t.month, t.day, 23, 59)
      : t;
}

/// Whether one order passes. [value] gives the order's text for a filter
/// name, [qty] is the pieces in the whole order.
bool passesShipFilters(Map<String, Object?> on,
    {required String Function(String name) value,
    required num qty,
    required String shipBy,
    required DateTime now}) {
  for (final e in on.entries) {
    final want = e.value;
    final ok = switch (want) {
      null => true,
      Set<String> set => set.isEmpty || set.contains(value(e.key)),
      (String way, num n) => switch (way) {
          'Greater than' => qty > n,
          'Less than' => qty < n,
          _ => qty == n,
        },
      Days days => days.has(e.key == 'Fulfil by' ? shipBy : value(e.key)),
      int hours => () {
          final t = deadline(shipBy);
          if (t == null) return false;
          final left = t.difference(now);
          return !left.isNegative && left <= Duration(hours: hours);
        }(),
      String text => text.isEmpty ||
          (e.key == 'Buyer pincode'
              ? value(e.key).startsWith(text)
              : e.key == 'Payment mode'
                  ? value(e.key).toUpperCase().contains('COD') ==
                      (text == 'COD')
                  : value(e.key) == text),
      _ => true,
    };
    if (!ok) return false;
  }
  return true;
}
