import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'data.dart';
import 'ui.dart';
import 'widgets.dart';
import 'trash.dart';

/// Bulk select: tick boxes on rows, "Select all" and actions for the ticked
/// rows. Actions only ever touch rows that are on screen under the current
/// search and filters.

class BulkAction<T> {
  const BulkAction(this.label, this.icon, this.run);
  final String label;
  final IconData icon;

  /// Returns true when done (the ticks are then cleared), false if the user
  /// backed out.
  final Future<bool> Function(List<T> rows) run;
}

class BulkBar<T> extends StatefulWidget {
  const BulkBar(
      {super.key,
      required this.rows,
      required this.keyOf,
      required this.picked,
      required this.onChanged,
      required this.actions});
  final List<T> rows;
  final String Function(T row) keyOf;
  final Set<String> picked;
  final VoidCallback onChanged;
  final List<BulkAction<T>> actions;

  @override
  State<BulkBar<T>> createState() => _BulkBarState<T>();
}

class _BulkBarState<T> extends State<BulkBar<T>> {
  bool _busy = false;

  Future<void> _run(BulkAction<T> a, List<T> rows) async {
    setState(() => _busy = true);
    try {
      if (await a.run(rows)) {
        widget.picked.clear();
        widget.onChanged();
      }
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.rows.isEmpty) return const SizedBox.shrink();
    final chosen = [
      for (final r in widget.rows)
        if (widget.picked.contains(widget.keyOf(r))) r
    ];
    final all = chosen.length == widget.rows.length;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: chosen.isEmpty ? Colors.white : AppColors.mint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Checkbox(
                tristate: true,
                value: all ? true : (chosen.isEmpty ? false : null),
                onChanged: (_) {
                  widget.picked.clear();
                  if (!all) widget.picked.addAll(widget.rows.map(widget.keyOf));
                  widget.onChanged();
                },
              ),
              Text(
                  chosen.isEmpty
                      ? 'Select all (${widget.rows.length})'
                      : '${chosen.length} selected',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: 6),
            ]),
            if (chosen.isNotEmpty) ...[
              for (final a in widget.actions)
                OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.white),
                    onPressed: _busy ? null : () => _run(a, chosen),
                    icon: Icon(a.icon, size: 18),
                    label: Text(a.label)),
              TextButton(
                  onPressed: () {
                    widget.picked.clear();
                    widget.onChanged();
                  },
                  child: const Text('Clear')),
            ],
          ]),
    );
  }
}

/// A row with a tick box in front.
class Pickable extends StatelessWidget {
  const Pickable(
      {super.key,
      required this.id,
      required this.picked,
      required this.onChanged,
      required this.child});
  final String id;
  final Set<String> picked;
  final VoidCallback onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(children: [
        Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Checkbox(
            value: picked.contains(id),
            onChanged: (v) {
              v == true ? picked.add(id) : picked.remove(id);
              onChanged();
            },
          ),
        ),
        Expanded(child: child),
      ]);
}

/// Adds the time of each step, shown on the order's page.
Map<String, dynamic> stamped(Map<String, dynamic> data, [DateTime? now]) {
  final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final step = const {
    'Ready to ship': 'tPacked',
    'Shipped': 'tDispatched',
    'Delivered': 'tDelivered',
    'Cancelled': 'tCancelled',
  }[data['status']];
  return {
    ...data,
    if (step != null) step: at,
    if (data['picked'] == true) 'tPicked': at,
    if ('${data['manifest'] ?? ''}'.isNotEmpty) 'tManifest': at,
    if ('${data['picklist'] ?? ''}'.isNotEmpty) 'tPicklist': at,
  };
}

/// Same change to many documents, 400 at a time. [data] null = delete them.
Future<void> writeMany(
    Iterable<DocumentReference<Map<String, dynamic>>> refs,
    Map<String, dynamic>? data) async {
  if (data == null) return trashDocs(refs);
  final list = refs.toList();
  if (list.isNotEmpty && list.first.parent.id == 'orders') data = stamped(data);
  for (var i = 0; i < list.length; i += 400) {
    final b = db.batch();
    for (final r in list.skip(i).take(400)) {
      b.update(r, data);
    }
    await b.commit();
  }
}
