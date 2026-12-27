import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../data.dart';
import '../ims/files.dart';
import '../ui.dart';

/// One column of an order table.
class SoColumn<T> {
  const SoColumn(this.title, this.width, this.cell,
      {this.sort, this.filter, this.text});
  final String title;
  final double width;
  final Widget Function(T row) cell;

  /// Gives the column sort arrows.
  final Comparable<Object?> Function(T row)? sort;

  /// Name of the filter the column's funnel sets.
  final String? filter;

  /// Value in the CSV file; columns without it are left out.
  final String Function(T row)? text;
}

/// Text of a CSV file.
String csvText(List<List<String>> rows) => [
      for (final r in rows)
        [for (final c in r) '"${c.replaceAll('"', '""')}"'].join(',')
    ].join('\r\n');

/// A table with a coloured header, tick boxes, sorting, column filters, pages
/// and a CSV download.
class SoTable<T> extends StatefulWidget {
  const SoTable(
      {super.key,
      required this.rows,
      required this.columns,
      required this.keyOf,
      required this.picked,
      required this.onChanged,
      required this.filterOptions,
      required this.filters,
      required this.csvName,
      this.onTap});
  final List<T> rows;
  final List<SoColumn<T>> columns;
  final String Function(T row) keyOf;
  final Set<String> picked;
  final VoidCallback onChanged;

  /// Filter name -> the choices it has now.
  final Map<String, List<String>> filterOptions;
  final Map<String, String> filters;
  final String csvName;
  final void Function(T row)? onTap;

  @override
  State<SoTable<T>> createState() => _SoTableState<T>();
}

class _SoTableState<T> extends State<SoTable<T>> {
  int _size = 100, _page = 0;
  int? _by;
  bool _down = false;
  final _side = ScrollController();

  @override
  void dispose() {
    _side.dispose();
    super.dispose();
  }

  List<T> get _sorted {
    final list = [...widget.rows];
    final by = _by;
    if (by != null && by < widget.columns.length) {
      final key = widget.columns[by].sort;
      if (key != null) {
        list.sort((a, b) =>
            _down ? key(b).compareTo(key(a)) : key(a).compareTo(key(b)));
      }
    }
    return list;
  }

  Widget _head(int i, SoColumn<T> c) {
    const style = TextStyle(
        color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5);
    final chosen = widget.filters[c.filter];
    return SizedBox(
      width: c.width,
      child: Row(children: [
        Flexible(
          child: InkWell(
            onTap: c.sort == null
                ? null
                : () => setState(() {
                      _down = _by == i && !_down;
                      _by = i;
                    }),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                  child: Text(c.title,
                      overflow: TextOverflow.ellipsis, style: style)),
              if (c.sort != null)
                Icon(
                    _by != i
                        ? Icons.unfold_more
                        : _down
                            ? Icons.arrow_downward
                            : Icons.arrow_upward,
                    size: 15,
                    color: Colors.white),
            ]),
          ),
        ),
        if (c.filter != null)
          PopupMenuButton<String>(
            tooltip: 'Filter ${c.title}',
            padding: EdgeInsets.zero,
            icon: Icon(
                chosen == null ? Icons.filter_alt_outlined : Icons.filter_alt,
                size: 16,
                color: chosen == null ? Colors.white : AppColors.accent),
            onSelected: (v) {
              v.isEmpty
                  ? widget.filters.remove(c.filter)
                  : widget.filters[c.filter!] = v;
              _page = 0;
              widget.picked.clear();
              widget.onChanged();
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: '', child: Text('Select all')),
              for (final v in widget.filterOptions[c.filter] ?? const [])
                PopupMenuItem(value: v, child: Text(v)),
            ],
          ),
      ]),
    );
  }

  void _csv(List<T> all) {
    final cols = [
      for (final c in widget.columns)
        if (c.text != null) c
    ];
    final picked = [
      for (final r in all)
        if (widget.picked.contains(widget.keyOf(r))) r
    ];
    giveFile(
        context,
        '${widget.csvName}-${today()}.csv',
        utf8.encode(csvText([
          [for (final c in cols) c.title],
          for (final r in picked.isEmpty ? all : picked)
            [for (final c in cols) c.text!(r)],
        ])));
  }

  void _tickAll(List<T> all, int ticked) {
    final ids = all.map(widget.keyOf);
    ticked == all.length
        ? widget.picked.removeAll(ids.toList())
        : widget.picked.addAll(ids);
    widget.onChanged();
  }

  /// The phone's view: select, sort and filter on top, then cards.
  Widget _cards(
      List<T> all, List<T> shown, int page, int pages, int ticked) {
    final sortable = [
      for (final (i, c) in widget.columns.indexed)
        if (c.sort != null) (i, c)
    ];
    return Column(children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(children: [
          Checkbox(
              tristate: true,
              value: ticked == 0
                  ? false
                  : ticked == all.length
                      ? true
                      : null,
              onChanged: (_) => _tickAll(all, ticked)),
          Text(ticked > 0 ? '$ticked selected' : '${all.length} records',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          if (sortable.isNotEmpty)
            PopupMenuButton<int>(
              tooltip: 'Sort',
              icon: const Icon(Icons.swap_vert, color: AppColors.primary),
              onSelected: (i) => setState(() {
                _down = _by == i && !_down;
                _by = i;
              }),
              itemBuilder: (_) => [
                for (final (i, c) in sortable)
                  PopupMenuItem(value: i, child: Text(c.title)),
              ],
            ),
          for (final c in widget.columns)
            if (c.filter != null)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: PopupMenuButton<String>(
                  tooltip: 'Filter ${c.title}',
                  onSelected: (v) {
                    v.isEmpty
                        ? widget.filters.remove(c.filter)
                        : widget.filters[c.filter!] = v;
                    _page = 0;
                    widget.picked.clear();
                    widget.onChanged();
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: '', child: Text('Select all')),
                    for (final v
                        in widget.filterOptions[c.filter] ?? const [])
                      PopupMenuItem(value: v, child: Text(v)),
                  ],
                  child: Chip(
                    label: Text(widget.filters[c.filter] ?? c.title),
                    backgroundColor: widget.filters[c.filter] == null
                        ? Colors.white
                        : AppColors.mint,
                  ),
                ),
              ),
          IconButton(
              tooltip: 'Download CSV',
              onPressed: all.isEmpty ? null : () => _csv(all),
              icon: const Icon(Icons.download)),
        ]),
      ),
      Expanded(
        child: shown.isEmpty
            ? const Center(
                child: Text('No records.',
                    style: TextStyle(color: AppColors.muted)))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 90),
                itemCount: shown.length,
                itemBuilder: (context, i) => _card(shown[i])),
      ),
      if (pages > 1)
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              tooltip: 'Previous page',
              onPressed:
                  page == 0 ? null : () => setState(() => _page = page - 1),
              icon: const Icon(Icons.chevron_left)),
          Text('${page + 1} / $pages'),
          IconButton(
              tooltip: 'Next page',
              onPressed: page >= pages - 1
                  ? null
                  : () => setState(() => _page = page + 1),
              icon: const Icon(Icons.chevron_right)),
        ]),
    ]);
  }

  Widget _card(T row) {
    final id = widget.keyOf(row);
    final on = widget.picked.contains(id);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: on ? AppColors.mint : Colors.white,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: widget.onTap == null ? null : () => widget.onTap!(row),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 12, 10),
          child:
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Checkbox(
                value: on,
                onChanged: (v) {
                  v == true
                      ? widget.picked.add(id)
                      : widget.picked.remove(id);
                  widget.onChanged();
                }),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final c in widget.columns)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 92,
                                child: Text(c.title,
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        color: AppColors.muted)),
                              ),
                              Expanded(child: c.cell(row)),
                            ]),
                      ),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = _sorted;
    final pages = max(1, (all.length / _size).ceil());
    final page = min(_page, pages - 1);
    final shown = all.skip(page * _size).take(_size).toList();
    final ticked =
        all.where((r) => widget.picked.contains(widget.keyOf(r))).length;
    final width =
        widget.columns.fold<double>(70, (a, c) => a + c.width + 12);

    Widget line(T row, int i) {
      final id = widget.keyOf(row);
      return InkWell(
        onTap: widget.onTap == null ? null : () => widget.onTap!(row),
        child: Container(
          color: widget.picked.contains(id)
              ? AppColors.mint
              : i.isOdd
                  ? AppColors.bg
                  : Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            SizedBox(
              width: 54,
              child: Checkbox(
                  value: widget.picked.contains(id),
                  onChanged: (v) {
                    v == true
                        ? widget.picked.add(id)
                        : widget.picked.remove(id);
                    widget.onChanged();
                  }),
            ),
            for (final c in widget.columns) ...[
              SizedBox(width: c.width, child: c.cell(row)),
              const SizedBox(width: 12),
            ],
          ]),
        ),
      );
    }

    // A phone cannot show a wide table: one card for each row instead.
    if (MediaQuery.sizeOf(context).width < 700) {
      return _cards(all, shown, page, pages, ticked);
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
          boxShadow: AppColors.softShadow),
      child: Column(children: [
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            return Scrollbar(
              controller: _side,
              child: SingleChildScrollView(
                controller: _side,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: max(width, box.maxWidth),
                  height: box.maxHeight,
                  child: Column(children: [
                    Container(
                      color: AppColors.side,
                      height: 46,
                      child: Row(children: [
                        SizedBox(
                          width: 54,
                          child: Checkbox(
                            side: const BorderSide(
                                color: Colors.white, width: 1.6),
                            tristate: true,
                            value: ticked == 0
                                ? false
                                : ticked == all.length
                                    ? true
                                    : null,
                            onChanged: (_) {
                              final ids = all.map(widget.keyOf);
                              ticked == all.length
                                  ? widget.picked.removeAll(ids.toList())
                                  : widget.picked.addAll(ids);
                              widget.onChanged();
                            },
                          ),
                        ),
                        for (final (i, c) in widget.columns.indexed) ...[
                          _head(i, c),
                          const SizedBox(width: 12),
                        ],
                      ]),
                    ),
                    Expanded(
                      child: shown.isEmpty
                          ? const Center(
                              child: Text('No records.',
                                  style: TextStyle(color: AppColors.muted)))
                          : ListView.builder(
                              itemCount: shown.length,
                              itemBuilder: (context, i) => line(shown[i], i)),
                    ),
                  ]),
                ),
              ),
            );
          }),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 18,
              children: [
                Wrap(
                    spacing: 14,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                          'Total results: ${all.length}'
                          '${ticked > 0 ? '  |  $ticked selected' : ''}',
                          style: const TextStyle(fontSize: 12.5)),
                      TextButton.icon(
                        onPressed: all.isEmpty
                            ? null
                            : () {
                                final cols = [
                                  for (final c in widget.columns)
                                    if (c.text != null) c
                                ];
                                final picked = [
                                  for (final r in all)
                                    if (widget.picked.contains(widget.keyOf(r)))
                                      r
                                ];
                                giveFile(
                                    context,
                                    '${widget.csvName}-${today()}.csv',
                                    utf8.encode(csvText([
                                      [for (final c in cols) c.title],
                                      for (final r
                                          in picked.isEmpty ? all : picked)
                                        [for (final c in cols) c.text!(r)],
                                    ])));
                              },
                        icon: const Icon(Icons.download, size: 16),
                        label: const Text('Download CSV'),
                      ),
                    ]),
                Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('Entries per page',
                          style: TextStyle(fontSize: 12.5)),
                      DropdownButton<int>(
                        value: _size,
                        isDense: true,
                        items: [
                          for (final v in const [20, 50, 100, 200, 500])
                            DropdownMenuItem(value: v, child: Text('$v'))
                        ],
                        onChanged: (v) => setState(() {
                          _size = v!;
                          _page = 0;
                        }),
                      ),
                      IconButton(
                          tooltip: 'Previous page',
                          onPressed: page == 0
                              ? null
                              : () => setState(() => _page = page - 1),
                          icon: const Icon(Icons.chevron_left)),
                      Text('${page + 1} / $pages',
                          style: const TextStyle(fontSize: 12.5)),
                      IconButton(
                          tooltip: 'Next page',
                          onPressed: page >= pages - 1
                              ? null
                              : () => setState(() => _page = page + 1),
                          icon: const Icon(Icons.chevron_right)),
                    ]),
              ]),
        ),
      ]),
    );
  }
}
