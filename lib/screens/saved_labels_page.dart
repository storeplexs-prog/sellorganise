import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../label_store.dart';
import '../labels/save.dart';
import '../widgets.dart';
import 'dispatch_page.dart' show splitIds;
import 'order_detail_page.dart';

/// Find an old label by order ID or tracking ID and download it again.
class SavedLabelsPage extends StatefulWidget {
  const SavedLabelsPage({super.key});

  @override
  State<SavedLabelsPage> createState() => _SavedLabelsPageState();
}

class _SavedLabelsPageState extends State<SavedLabelsPage> {
  String _find = '';

  @override
  void initState() {
    super.initState();
    pruneLabels().catchError((Object e) => debugPrint('Old labels: $e'));
  }

  /// Downloads the saved labels of many IDs pasted together.
  Future<void> _many() async {
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Get many labels again'),
        content: SizedBox(
          width: 420,
          child: TextField(
              controller: text,
              minLines: 6,
              maxLines: 12,
              decoration: const InputDecoration(
                  hintText: 'Paste order or tracking IDs, one on each line')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Download')),
        ],
      ),
    );
    if (ok != true) return;
    final missing = <String>[];
    for (final id in splitIds(text.text)) {
      final got = await col('labels')
          .where('keys', arrayContains: labelKey(id))
          .limit(1)
          .get();
      if (!mounted) return;
      if (got.docs.isEmpty) {
        missing.add(id);
      } else {
        await _download(got.docs.first.data());
      }
    }
    if (mounted && missing.isNotEmpty) {
      toast(context, 'No saved label for: ${missing.join(', ')}');
    }
  }

  Future<void> _download(Map<String, dynamic> m) async {
    try {
      final bytes = unpackLabel((m['data'] as Blob).bytes);
      final name =
          'label-${s(m['orderId']).replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf';
      if (kIsWeb) {
        await XFile.fromData(bytes, name: name, mimeType: 'application/pdf')
            .saveTo(name);
        if (mounted) toast(context, 'Downloaded $name');
      } else {
        final path = await saveLabelFile(name, bytes);
        if (mounted) toast(context, 'Saved: $path');
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not save the label: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Type or scan the full order ID or tracking ID, then press Enter'),
            onSubmitted: (v) => setState(() => _find = labelKey(v)),
          ),
        ),
        TextButton.icon(
            onPressed: _many,
            icon: const Icon(Icons.content_paste, size: 18),
            label: const Text('Many IDs at once')),
        Expanded(
          child: QueryList(
            key: ValueKey(_find),
            query: _find.isEmpty
                ? col('labels').orderBy('at', descending: true).limit(30)
                : col('labels').where('keys', arrayContains: _find),
            builder: (context, docs) {
              if (docs.isEmpty) {
                return EmptyState(
                    _find.isEmpty ? 'No saved label yet.' : 'No label with this ID.',
                    icon: Icons.receipt_long_outlined,
                    hint: 'Labels are saved when you sort them, for $labelDays days.');
              }
              return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                for (final d in docs) _row(d.data()),
              ]);
            },
          ),
        ),
      ]);

  Widget _row(Map<String, dynamic> m) => Card(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: ListTile(
          onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => OrderDetailPage(s(m['orderId'])))),
          title: Text(s(m['orderId'])),
          subtitle: Text([
            s(m['platform']),
            s(m['sku']),
            '${labelDaysLeft(n(m['at']).toInt(), DateTime.now())} days left',
          ].where((x) => x.isNotEmpty).join(' · ')),
          trailing: OutlinedButton.icon(
              onPressed: () => _download(m),
              icon: const Icon(Icons.download, size: 18),
              label: const Text('Label')),
        ),
      );
}
