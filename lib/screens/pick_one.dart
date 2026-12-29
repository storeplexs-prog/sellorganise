import 'package:flutter/material.dart';

/// Choose from a list with a search box: a sheet from the bottom on a phone,
/// a small window on PC. What is typed can also be used as it is.
/// [options] are (value, second line). Returns null if closed.
Future<String?> pickOne(BuildContext context,
    {required String title, required List<(String, String)> options}) {
  final body = _PickList(title: title, options: options);
  if (MediaQuery.sizeOf(context).width >= 600) {
    return showDialog<String>(
        context: context,
        builder: (c) => Dialog(
            child: SizedBox(width: 420, height: 520, child: body)));
  }
  return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: FractionallySizedBox(heightFactor: 0.85, child: body),
          ));
}

class _PickList extends StatefulWidget {
  const _PickList({required this.title, required this.options});
  final String title;
  final List<(String, String)> options;

  @override
  State<_PickList> createState() => _PickListState();
}

class _PickListState extends State<_PickList> {
  String _typed = '';

  @override
  Widget build(BuildContext context) {
    final t = _typed.trim();
    final found = [
      for (final o in widget.options)
        if ('${o.$1} ${o.$2}'.toLowerCase().contains(t.toLowerCase())) o
    ];
    final isNew = t.isNotEmpty &&
        !widget.options.any((o) => o.$1.toLowerCase() == t.toLowerCase());
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: TextField(
          decoration: InputDecoration(
              labelText: widget.title, prefixIcon: const Icon(Icons.search)),
          onChanged: (v) => setState(() => _typed = v),
          onSubmitted: (v) {
            if (v.trim().isNotEmpty) Navigator.pop(context, v.trim());
          },
        ),
      ),
      Expanded(
        child: ListView(children: [
          if (isNew)
            ListTile(
                leading: const Icon(Icons.add),
                title: Text('Use "$t"'),
                onTap: () => Navigator.pop(context, t)),
          for (final o in found)
            ListTile(
                title: Text(o.$1),
                subtitle: o.$2.isEmpty ? null : Text(o.$2),
                onTap: () => Navigator.pop(context, o.$1)),
        ]),
      ),
    ]);
  }
}
