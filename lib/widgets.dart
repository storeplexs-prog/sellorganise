import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'data.dart';
import 'popup.dart';
import 'ui.dart';

/// Live list of account names.
class AccountsBuilder extends StatelessWidget {
  const AccountsBuilder({super.key, required this.builder});
  final Widget Function(BuildContext context, List<String> accounts) builder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: col('accounts').orderBy('order').snapshots(),
      builder: (context, snap) {
        final names = snap.hasData
            ? snap.data!.docs.map((d) => s(d.data()['name'])).toList()
            : <String>[];
        return builder(context, names);
      },
    );
  }
}

/// Live query with loading and error states.
class QueryList extends StatelessWidget {
  const QueryList({super.key, required this.query, required this.builder});
  final Query<Map<String, dynamic>> query;
  final Widget Function(BuildContext context, List<Doc> docs) builder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: query.snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Could not load data:\n${snap.error}',
                  textAlign: TextAlign.center),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return builder(context, [
          for (final d in snap.data!.docs)
            if (d.reference.parent.id != 'orders' || !isGhost(d.data())) d
        ]);
      },
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, this.color, {super.key});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 12, color: color, fontWeight: FontWeight.w600)),
    );
  }
}

/// Says at a glance whether an order's label was downloaded, and when.
class LabelMark extends StatelessWidget {
  const LabelMark(this.at, {super.key});

  /// When it was downloaded (milliseconds), null if never.
  final dynamic at;

  @override
  Widget build(BuildContext context) {
    final done = at is num;
    final color = done ? const Color(0xFF12915A) : const Color(0xFFD9342B);
    var when = '';
    if (done) {
      final d = DateTime.fromMillisecondsSinceEpoch((at as num).toInt());
      String two(int v) => v.toString().padLeft(2, '0');
      when = ' ${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(done ? Icons.check_circle : Icons.download_for_offline_outlined,
          size: 15, color: color),
      const SizedBox(width: 4),
      Flexible(
        child: Text(done ? 'Label downloaded$when' : 'Label not downloaded',
            style: TextStyle(
                fontSize: 12, color: color, fontWeight: FontWeight.w700)),
      ),
    ]);
  }
}

Color priorityColor(String p) => switch (p) {
      'High' => Colors.red,
      'Medium' => Colors.orange,
      _ => Colors.blueGrey,
    };

Color orderStatusColor(String st) => switch (st) {
      'Delivered' => Colors.green,
      'Pending' || 'Ready to ship' => Colors.orange,
      'Shipped' => Colors.blue,
      'Cancelled' => Colors.blueGrey,
      _ => Colors.red, // RTO, Customer return
    };

/// Figure tile: coloured left edge, tinted icon box, big number.
class StatCard extends StatelessWidget {
  const StatCard(
      {super.key,
      required this.label,
      required this.value,
      this.icon,
      this.color,
      this.onTap,
      this.width = 210});
  final String label;
  final String value;
  final IconData? icon;
  final Color? color;
  final VoidCallback? onTap;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.primary;
    // On a phone two tiles stand side by side, not one long column.
    final screen = MediaQuery.sizeOf(context).width;
    return SizedBox(
      width: screen < 600 && width == 210 ? (screen - 72) / 2 : width,
      child: HoverLift(
          child: Card(
        margin: EdgeInsets.zero,
        elevation: 3,
        shadowColor: const Color(0x33232A6B),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.muted)),
                  ),
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: c.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon ?? Icons.insights, color: c, size: 16),
                  ),
                ]),
                const SizedBox(height: 10),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: _CountText(value),
                ),
              ],
            ),
          ),
        ),
      )),
    );
  }
}

/// Big figure; whole numbers count up.
class _CountText extends StatelessWidget {
  const _CountText(this.value);
  final String value;

  static const _style = TextStyle(
      fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.text);

  @override
  Widget build(BuildContext context) {
    final x = int.tryParse(value);
    if (x == null) return Text(value, style: _style);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: x.toDouble()),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => Text('${v.round()}', style: _style),
    );
  }
}

Future<bool> confirm(BuildContext context, String message) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(d, false), child: const Text('No')),
        FilledButton(
            onPressed: () => Navigator.pop(d, true), child: const Text('Yes')),
      ],
    ),
  );
  return ok ?? false;
}

void toast(BuildContext context, String msg) => showPopup(context, msg);

// ---------- Generic add / edit form ----------

enum FieldType { text, multiline, number, choice, date, check }

class FieldSpec {
  const FieldSpec(this.key, this.label,
      {this.type = FieldType.text,
      this.options = const [],
      this.required = false});
  final String key;
  final String label;
  final FieldType type;
  final List<String> options;
  final bool required;
}

String _numText(dynamic v) {
  if (v == null || v == '') return '';
  final x = n(v);
  return x == x.roundToDouble() ? x.toInt().toString() : x.toString();
}

/// Opens a form. Returns the values, or null if cancelled.
Future<Map<String, dynamic>?> showRecordForm(
  BuildContext context, {
  required String title,
  required List<FieldSpec> fields,
  Map<String, dynamic>? initial,
  Future<void> Function()? onDelete,
  // What is wrong with the answers, or null. The form stays open and says it.
  String? Function(Map<String, dynamic> out)? check,
}) {
  final init = initial ?? const <String, dynamic>{};
  final ctrls = <String, TextEditingController>{};
  final values = <String, dynamic>{};
  for (final f in fields) {
    final v = init[f.key];
    switch (f.type) {
      case FieldType.text:
      case FieldType.multiline:
        ctrls[f.key] = TextEditingController(text: v == null ? '' : '$v');
      case FieldType.number:
        ctrls[f.key] = TextEditingController(text: _numText(v));
      case FieldType.choice:
        values[f.key] = (v is String && f.options.contains(v))
            ? v
            : (f.options.isNotEmpty ? f.options.first : null);
      case FieldType.date:
        values[f.key] = (v is String && v.isNotEmpty)
            ? v
            : (f.required ? today() : null);
      case FieldType.check:
        values[f.key] = v == true;
    }
  }

  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (ctx) {
      String? error;
      return StatefulBuilder(builder: (ctx, setS) {
        Widget field(FieldSpec f) {
          final deco = InputDecoration(
              labelText: f.required ? '${f.label} *' : f.label,
              border: const OutlineInputBorder());
          return switch (f.type) {
            FieldType.text => TextField(controller: ctrls[f.key], decoration: deco),
            FieldType.multiline => TextField(
                controller: ctrls[f.key], decoration: deco, maxLines: 3),
            FieldType.number => TextField(
                controller: ctrls[f.key],
                decoration: deco,
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true, signed: true)),
            FieldType.choice => InputDecorator(
                decoration: deco,
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: values[f.key] as String?,
                    isExpanded: true,
                    isDense: true,
                    items: f.options
                        .map((o) => DropdownMenuItem<String>(
                            value: o,
                            child: Text(o, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) => setS(() => values[f.key] = v),
                  ),
                ),
              ),
            FieldType.date => InkWell(
                onTap: () async {
                  final cur =
                      parseDate(values[f.key]) ?? DateTime.now();
                  final d = await showDatePicker(
                      context: ctx,
                      initialDate: cur,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035));
                  if (d != null) setS(() => values[f.key] = ymd(d));
                },
                child: InputDecorator(
                  decoration: deco.copyWith(
                    suffixIcon: (values[f.key] != null && !f.required)
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () =>
                                setS(() => values[f.key] = null))
                        : const Icon(Icons.calendar_today),
                  ),
                  child: Text(values[f.key] == null
                      ? 'No date'
                      : dayFmt.format(parseDate(values[f.key])!)),
                ),
              ),
            FieldType.check => CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: values[f.key] == true,
                onChanged: (v) => setS(() => values[f.key] = v ?? false),
                title: Text(f.label),
              ),
          };
        }

        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 6),
                  for (final f in fields)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: field(f)),
                  if (error != null)
                    Text(error!,
                        style: TextStyle(
                            color: Theme.of(ctx).colorScheme.error)),
                ],
              ),
            ),
          ),
          actions: [
            if (onDelete != null)
              TextButton(
                onPressed: () async {
                  final ok = await confirm(ctx, 'Delete this?');
                  if (!ok) return;
                  await onDelete();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: Text('Delete',
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              ),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final out = <String, dynamic>{...values};
                for (final f in fields) {
                  final c = ctrls[f.key];
                  if (c == null) continue;
                  final t = c.text.trim();
                  if (f.type == FieldType.number) {
                    out[f.key] =
                        t.isEmpty ? null : num.tryParse(t.replaceAll(',', ''));
                  } else {
                    out[f.key] = t;
                  }
                }
                final missing = fields
                    .where((f) =>
                        f.required && (out[f.key] == null || out[f.key] == ''))
                    .map((f) => f.label)
                    .toList();
                if (missing.isNotEmpty) {
                  setS(() => error = 'Please fill: ${missing.join(', ')}');
                  return;
                }
                final wrong = check?.call(out);
                if (wrong != null) {
                  setS(() => error = wrong);
                  return;
                }
                Navigator.pop(ctx, out);
              },
              child: const Text('Save'),
            ),
          ],
        );
      });
    },
  );
}

/// What a list shows when it has nothing: an icon, a line and a hint.
class EmptyState extends StatelessWidget {
  const EmptyState(this.title,
      {super.key, this.icon = Icons.inbox_outlined, this.hint});
  final String title;
  final IconData icon;
  final String? hint;

  @override
  Widget build(BuildContext context) => Center(
          child: Appear(
              child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.4, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Curves.elasticOut,
              builder: (_, v, child) =>
                  Transform.scale(scale: v, child: child),
              child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.border)),
              child: Icon(icon, size: 26, color: AppColors.muted),
            )),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700)),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(hint!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 12.5, color: AppColors.muted)),
            ],
          ]),
        ),
      ));
}
