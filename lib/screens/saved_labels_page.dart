import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../label_store.dart';
import '../labels/save.dart';
import '../widgets.dart';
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
