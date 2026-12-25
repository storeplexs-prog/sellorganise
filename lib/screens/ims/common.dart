import 'package:flutter/material.dart';

import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ui.dart';
import '../../widgets.dart';

const mutedSmall = TextStyle(fontSize: 12, color: AppColors.muted);

/// Search box used on every IMS page.
class SearchBox extends StatelessWidget {
  const SearchBox({super.key, required this.hint, required this.onChanged});
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 280,
        child: TextField(
          decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search), hintText: hint),
          onChanged: (v) => onChanged(v.trim().toLowerCase()),
        ),
      );
}

/// Simple dropdown with a label.
class Drop<T> extends StatelessWidget {
  const Drop(
      {super.key,
      required this.label,
      required this.value,
      required this.items,
      required this.onChanged,
      this.width});
  final String label;
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;
  final double? width;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: InputDecorator(
          decoration: InputDecoration(labelText: label),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: items.containsKey(value) ? value : null,
              isExpanded: true,
              isDense: true,
              items: [
                for (final e in items.entries)
                  DropdownMenuItem<T>(
                      value: e.key,
                      child: Text(e.value, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
        ),
      );
}

/// Field that opens a searchable list. With [allowNew] a typed name that is
/// not in the list can be used too.
class PickField extends StatelessWidget {
  const PickField(
      {super.key,
      required this.label,
      required this.value,
      required this.options,
      required this.onPicked,
      this.allowNew = false,
      this.width});
  final String label;
  final String value;

  /// value -> second line
  final Map<String, String> options;
  final ValueChanged<String> onPicked;
  final bool allowNew;
  final double? width;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            final v =
                await pickFrom(context, label, options, allowNew: allowNew);
            if (v != null) onPicked(v);
          },
          child: InputDecorator(
            isEmpty: value.isEmpty,
            decoration: InputDecoration(
                labelText: label, suffixIcon: const Icon(Icons.expand_more)),
            child: value.isEmpty
                ? null
                : Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
      );
}

/// Searchable list in a dialog. Returns the choice, or null.
Future<String?> pickFrom(
        BuildContext context, String label, Map<String, String> options,
        {bool allowNew = false}) =>
    showDialog<String>(
        context: context,
        builder: (ctx) {
          var q = '';
          return StatefulBuilder(builder: (ctx, setS) {
            final k = q.toLowerCase();
            final found = options.entries
                .where((e) => '${e.key} ${e.value}'.toLowerCase().contains(k))
                .toList();
            final isNew = allowNew &&
                validName(q) &&
                findCode(q, options.keys) == null;
            return AlertDialog(
              title: Text(label),
              content: SizedBox(
                width: 440,
                height: 400,
                child: Column(children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: allowNew ? 'Search or type a new one' : 'Search'),
                    onChanged: (v) => setS(() => q = v.trim()),
                  ),
                  const SizedBox(height: 8),
                  if (isNew)
                    ListTile(
                      leading: const Icon(Icons.add, color: AppColors.primary),
                      title: Text('Add "$q"'),
                      onTap: () => Navigator.pop(ctx, q),
                    ),
                  Expanded(
                    child: found.isEmpty
                        ? Center(
                            child: Text(isNew ? '' : 'Nothing found',
                                style: mutedSmall))
                        : ListView.builder(
                            itemCount: found.length,
                            itemBuilder: (_, i) => ListTile(
                              dense: true,
                              title: Text(found[i].key),
                              subtitle: found[i].value.isEmpty
                                  ? null
                                  : Text(found[i].value),
                              onTap: () => Navigator.pop(ctx, found[i].key),
                            ),
                          ),
                  ),
                ]),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel')),
              ],
            );
          });
        },
      );

Map<String, String> skuOptions(ImsData d,
        {bool Function(Msku m)? where}) =>
    {
      for (final m in d.items)
        if (where == null || where(m)) m.code: m.name
    };

/// Shelves already used anywhere, plus "Main".
Map<String, String> shelfOptions(ImsData d) =>
    {for (final s in d.shelves) s: ''};

/// Top line of a page: filters on the left, buttons on the right.
class ToolBar extends StatelessWidget {
  const ToolBar({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: children),
        ),
      );
}

/// Filter chips with counts.
class TabChips extends StatelessWidget {
  const TabChips(
      {super.key,
      required this.tabs,
      required this.value,
      required this.onChanged});

  /// name -> count (null = no count)
  final Map<String, int?> tabs;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (final e in tabs.entries)
          ChoiceChip(
            showCheckmark: false,
            label: Text(e.value == null ? e.key : '${e.key} (${e.value})'),
            selected: e.key == value,
            onSelected: (_) => onChanged(e.key),
          ),
      ]);
}

/// One row card: main text left, extra figures and buttons right / below.
class RowCard extends StatelessWidget {
  const RowCard(
      {super.key,
      required this.title,
      this.subtitle,
      this.under,
      this.right = const [],
      this.onTap,
      this.leading});
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? under;
  final List<Widget> right;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        if (subtitle != null && subtitle!.isNotEmpty)
          Text(subtitle!, style: mutedSmall),
        if (under != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: under),
      ],
    );
    final left = leading == null
        ? words
        : Row(mainAxisSize: MainAxisSize.min, children: [
            leading!,
            const SizedBox(width: 12),
            Flexible(child: words),
          ]);
    final figures = Wrap(
        spacing: 14,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: right);
    return Card(
      elevation: 2,
      shadowColor: const Color(0x22232A6B),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: LayoutBuilder(
            builder: (_, box) => box.maxWidth >= 620
                ? Row(children: [
                    Expanded(child: left),
                    const SizedBox(width: 12),
                    figures,
                  ])
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                        left,
                        if (right.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          figures,
                        ],
                      ]),
          ),
        ),
      ),
    );
  }
}

class Figure extends StatelessWidget {
  const Figure(this.label, this.value, {super.key, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 74,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(value,
              maxLines: 1,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: color ?? AppColors.text)),
          Text(label, maxLines: 1, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        ]),
      );
}

class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
            child: Text(text,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted))),
      );
}

class ErrorBox extends StatelessWidget {
  const ErrorBox(this.errors, {super.key});
  final List<String> errors;

  @override
  Widget build(BuildContext context) => errors.isEmpty
      ? const SizedBox.shrink()
      : Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: AppColors.red.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(12)),
          child: Text(
              [
                ...errors.take(8),
                if (errors.length > 8) '… and ${errors.length - 8} more',
              ].join('\n'),
              style: const TextStyle(color: AppColors.red)),
        );
}

/// Button that cannot be pressed twice while its work runs, and shows a
/// message when the work fails.
class BusyButton extends StatefulWidget {
  const BusyButton(
      {super.key,
      required this.label,
      required this.onPressed,
      this.icon,
      this.outlined = false});
  final String label;
  final IconData? icon;
  final Future<void> Function()? onPressed;
  final bool outlined;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } catch (e) {
      if (mounted) toast(context, 'Not saved: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final press = _busy || widget.onPressed == null ? null : _run;
    final icon = _busy
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(widget.icon ?? Icons.check, size: 18);
    return widget.outlined
        ? OutlinedButton.icon(
            onPressed: press, icon: icon, label: Text(widget.label))
        : FilledButton.icon(
            onPressed: press, icon: icon, label: Text(widget.label));
  }
}

/// Table of stock changes, shown before saving.
class ChangeTable extends StatelessWidget {
  const ChangeTable(this.changes, {super.key});
  final List<Change> changes;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final c in changes.take(200))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.code,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                          '${c.label} · ${c.shelf} · ${c.good ? 'Good' : 'Unsellable'}',
                          style: mutedSmall),
                    ]),
              ),
              Text('${qtyText(c.before)}  →  ${qtyText(c.after)}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
          ),
        if (changes.length > 200)
          Text('… and ${changes.length - 200} more', style: mutedSmall),
      ]);
}
