import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/ship_filters.dart';
import '../ui.dart';

/// The "Filter orders by" panel on the right: tick a filter to set it.
/// [on] is changed in place. [counts] is value -> orders, for each filter.
Future<void> showShipFilters(BuildContext context, Map<String, Object?> on,
        Map<String, Map<String, int>> counts,
        {required VoidCallback onClear}) =>
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close filters',
      transitionDuration: const Duration(milliseconds: 220),
      transitionBuilder: (_, a, __, child) => SlideTransition(
          position: Tween(begin: const Offset(1, 0), end: Offset.zero)
              .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
          child: child),
      pageBuilder: (context, _, __) => Align(
        alignment: Alignment.centerRight,
        child: _Panel(on, counts, onClear),
      ),
    );

class _Panel extends StatefulWidget {
  const _Panel(this.on, this.counts, this.onClear);
  final Map<String, Object?> on;
  final Map<String, Map<String, int>> counts;
  final VoidCallback onClear;

  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  Map<String, Object?> get on => widget.on;

  Object? _start(String name) {
    if (multiFilters.contains(name)) return <String>{};
    if (name == 'Buyer pincode') return '';
    return null;
  }

  Future<Days?> _days(Days? now) async {
    final got = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2025),
        lastDate: DateTime.now().add(const Duration(days: 60)),
        initialDateRange: now == null
            ? null
            : DateTimeRange(
                start: DateTime.parse(now.from), end: DateTime.parse(now.to)));
    return got == null ? now : Days(ymd(got.start), ymd(got.end));
  }

  Widget _drop<T>(String hint, T? value, Map<T, String> items,
          ValueChanged<T?> change) =>
      DropdownButtonFormField<T>(
        value: value,
        isExpanded: true,
        decoration: InputDecoration(hintText: hint, isDense: true),
        items: [
          for (final e in items.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value))
        ],
        onChanged: (v) => setState(() => change(v)),
      );

  Widget _control(String name) {
    final value = on[name];
    if (multiFilters.contains(name)) {
      final set = value as Set<String>;
      return OutlinedButton(
        onPressed: () async {
          await _pick(name, set);
          if (mounted) setState(() {});
        },
        child: Row(children: [
          Expanded(
              child: Text(set.isEmpty ? 'Select options…' : set.join(', '),
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
          const Icon(Icons.expand_more, size: 18),
        ]),
      );
    }
    switch (name) {
      case 'Quantity':
        final q = value as (String, num)?;
        if (q != null) _way = q.$1;
        return Row(children: [
          Expanded(
            child: _drop<String>('Equal to', q?.$1 ?? qtyWays.first,
                {for (final w in qtyWays) w: w}, (w) {
              if (q != null) on[name] = (w!, q.$2);
              _way = w!;
            }),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              initialValue: q == null ? '' : '${q.$2}',
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  hintText: 'Quantity', isDense: true),
              onChanged: (t) {
                final n = num.tryParse(t.trim());
                on[name] = n == null ? null : (_way, n);
              },
            ),
          ),
        ]);
      case 'Fulfil by' || 'Order date':
        final days = value as Days?;
        return OutlinedButton.icon(
          icon: const Icon(Icons.date_range, size: 18),
          label: Text(days == null ? name : '${days.from}  to  ${days.to}'),
          onPressed: () async {
            final got = await _days(days);
            if (mounted) setState(() => on[name] = got);
          },
        );
      case 'Replacement order':
        return _drop<String>(name, value as String?,
            const {'Yes': 'Yes', 'No': 'No'}, (v) => on[name] = v);
      case 'Payment mode':
        return _drop<String>(name, value as String?,
            const {'PREPAID': 'PREPAID', 'COD': 'COD'}, (v) => on[name] = v);
      case 'SLA criteria':
        return _drop<int>(
            name,
            value as int?,
            {
              0: 'All orders',
              for (final h in slaHours) h: 'Breaching in $h hours'
            },
            (v) => on[name] = v == 0 ? null : v);
      default:
        return TextFormField(
          initialValue: value as String? ?? '',
          keyboardType: TextInputType.number,
          decoration: InputDecoration(hintText: name, isDense: true),
          onChanged: (t) => on[name] = t.trim(),
        );
    }
  }

  String _way = qtyWays.first;

  /// Search, Select all and a tick for each value, with its order count.
  Future<void> _pick(String name, Set<String> chosen) async {
    final counts = widget.counts[name] ?? const <String, int>{};
    final all = {...counts.keys, ...chosen}.toList()..sort();
    var find = '';
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, set) {
        final shown = [
          for (final v in all)
            if (v.toLowerCase().contains(find)) v
        ];
        final every = shown.isNotEmpty && shown.every(chosen.contains);
        return AlertDialog(
          title: Text(name),
          content: SizedBox(
            width: 440,
            height: 420,
            child: Column(children: [
              TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search), hintText: 'Search'),
                  onChanged: (v) => set(() => find = v.trim().toLowerCase())),
              CheckboxListTile(
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Select all'),
                value: every,
                onChanged: (v) => set(() => v == true
                    ? chosen.addAll(shown)
                    : chosen.removeAll(shown)),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final v = shown[i];
                    final c = counts[v] ?? 0;
                    return CheckboxListTile(
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text('$v - ($c ${c == 1 ? 'Order' : 'Orders'})'),
                      value: chosen.contains(v),
                      onChanged: (x) => set(() =>
                          x == true ? chosen.add(v) : chosen.remove(v)),
                    );
                  },
                ),
              ),
            ]),
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done')),
          ],
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        elevation: 16,
        child: SizedBox(
          width: MediaQuery.sizeOf(context).width < 420
              ? MediaQuery.sizeOf(context).width
              : 400,
          height: double.infinity,
          child: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 8, 8),
                child: Row(children: [
                  const Expanded(
                      child: Text('Filter orders by',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w800))),
                  IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close)),
                ]),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final name in shipFilterNames) ...[
                      CheckboxListTile(
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        activeColor: AppColors.primary,
                        title: Text(name),
                        value: on.containsKey(name),
                        onChanged: (v) => setState(() => v == true
                            ? on[name] = _start(name)
                            : on.remove(name)),
                      ),
                      if (on.containsKey(name))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(48, 0, 8, 10),
                          child: _control(name),
                        ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  TextButton(
                      onPressed: () => setState(() {
                            on.clear();
                            widget.onClear();
                          }),
                      child: const Text('Clear all')),
                  const Spacer(),
                  FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Apply filters')),
                ]),
              ),
            ]),
          ),
        ),
      );
}
