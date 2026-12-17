import 'package:flutter/material.dart';

import '../data.dart';
import '../widgets.dart';

/// Master SKUs: one master code per product, with the listing SKUs that
/// belong to it. The label sorter uses the same map to make the packing list.
class MasterScreen extends StatefulWidget {
  const MasterScreen({super.key});

  @override
  State<MasterScreen> createState() => _MasterScreenState();
}

class _MasterScreenState extends State<MasterScreen> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Master SKUs')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TextField(
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search a master SKU or a listing SKU',
                isDense: true,
                border: OutlineInputBorder()),
            onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: QueryList(
            query: col('masterSkus').orderBy('code'),
            builder: (context, masters) {
              return QueryList(
                query: col('listingMap').orderBy('sku'),
                builder: (context, maps) {
                  final byMaster = <String, List<String>>{};
                  for (final m in maps) {
                    final d = m.data();
                    byMaster.putIfAbsent(s(d['master']), () => []).add(s(d['sku']));
                  }
                  final list = masters.where((m) {
                    if (_search.isEmpty) return true;
                    final d = m.data();
                    final skus = byMaster[s(d['code'])] ?? const <String>[];
                    return '${s(d['code'])} ${s(d['name'])} ${skus.join(' ')}'
                        .toLowerCase()
                        .contains(_search);
                  }).toList();
                  if (list.isEmpty) {
                    return const Center(child: Text('No master SKU found.'));
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final d = list[i].data();
                      final skus = byMaster[s(d['code'])] ?? const <String>[];
                      return ExpansionTile(
                        title: Text('${s(d['code'])}  ${s(d['name'])}'),
                        subtitle: Text(
                            '${s(d['contents'])} · ${n(d['locks']).toStringAsFixed(0)} lock, ${n(d['lights']).toStringAsFixed(0)} lights · ${skus.length} listings'),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final k in skus)
                                    Chip(
                                        label: Text(k),
                                        visualDensity: VisualDensity.compact),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}
