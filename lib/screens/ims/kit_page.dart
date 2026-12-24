import 'package:flutter/material.dart';

import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'common.dart';
import '../../bulk.dart';

/// Kit Production: pack bundles in advance from their parts.
class KitPage extends StatefulWidget {
  const KitPage(this.d, {super.key});
  final ImsData d;

  @override
  State<KitPage> createState() => _KitPageState();
}

class _KitPageState extends State<KitPage> {
  String _tab = 'Open jobs';
  final _picked = <String>{};

  Future<void> _finish(KitJob j) async {
    final b = widget.d.all[j.code];
    if (b == null) {
      toast(context, '${j.code} is not in your master SKUs any more');
      return;
    }
    final plan = planKit(b, j.qty, widget.d.all, j.id);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${qtyText(j.qty)} × ${j.code} packed?'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: plan.errors.isEmpty
                ? ChangeTable(plan.changes)
                : ErrorBox(plan.errors),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Back')),
          if (plan.errors.isEmpty)
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Yes, update stock')),
        ],
      ),
    );
    if (ok != true) return;
    await finishKitJob(j, plan);
    if (mounted) toast(context, '${j.id} done');
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final open = d.jobs.where((j) => j.open).toList();
    final closed = d.jobs.where((j) => !j.open).toList();
    final list = _tab == 'Open jobs' ? open : closed;
    return Column(children: [
      ToolBar(children: [
        TabChips(
            tabs: {'Open jobs': open.length, 'Closed jobs': closed.length},
            value: _tab,
            onChanged: (v) => setState(() => _tab = v)),
        FilledButton.icon(
            onPressed: () => showDialog<void>(
                context: context, builder: (_) => _NewJob(d)),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Create job')),
      ]),
      if (_tab == 'Open jobs')
        BulkBar<KitJob>(
          rows: list,
          keyOf: (j) => j.id,
          picked: _picked,
          onChanged: () => setState(() {}),
          actions: [
            BulkAction('Cancel jobs', Icons.close, (r) async {
              if (!await confirm(context, 'Cancel ${r.length} jobs?')) {
                return false;
              }
              for (final j in r) {
                await cancelKitJob(j);
              }
              return true;
            }),
          ],
        ),
      Expanded(
        child: list.isEmpty
            ? EmptyNote(_tab == 'Open jobs'
                ? 'No open job. Create one to pack combos in advance.'
                : 'No closed job yet.')
            : ListView.builder(
                padding: const EdgeInsets.only(top: 4, bottom: 40),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final j = list[i];
                  final b = d.all[j.code];
                  final card = RowCard(
                    key: ValueKey(j.id),
                    title: j.code,
                    subtitle: [
                      j.id,
                      if (j.by.isNotEmpty) j.by,
                      if (b != null)
                        b.parts.entries
                            .map((e) =>
                                '${qtyText(e.value * j.qty)} × ${e.key}')
                            .join(' + '),
                    ].join(' · '),
                    right: [
                      Figure('To pack', qtyText(j.qty)),
                      if (j.open) ...[
                        BusyButton(label: 'Done', onPressed: () => _finish(j)),
                        BusyButton(
                            label: 'Cancel',
                            icon: Icons.close,
                            outlined: true,
                            onPressed: () async {
                              if (await confirm(
                                  context, 'Cancel ${j.id}?')) {
                                await cancelKitJob(j);
                              }
                            }),
                      ] else
                        Pill(
                            j.status,
                            j.status == 'Done'
                                ? AppColors.green
                                : AppColors.muted),
                    ],
                  );
                  if (!j.open) return card;
                  return Pickable(
                      key: ValueKey('pick ${j.id}'),
                      id: j.id,
                      picked: _picked,
                      onChanged: () => setState(() {}),
                      child: card);
                },
              ),
      ),
    ]);
  }
}

class _NewJob extends StatefulWidget {
  const _NewJob(this.d);
  final ImsData d;

  @override
  State<_NewJob> createState() => _NewJobState();
}

class _NewJobState extends State<_NewJob> {
  String _code = '';
  final _qty = TextEditingController();

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final b = d.all[_code];
    final q = parseNum(_qty.text) ?? 0;
    final can = b == null ? null : buildable(b, d.all, d.blocked);
    final whole = q > 0 && q == q.roundToDouble();
    final enough = can != null && q <= can;
    return AlertDialog(
      title: const Text('New kit job'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 6),
                PickField(
                  label: 'Bundle SKU *',
                  value: _code,
                  options: skuOptions(d, where: (m) => m.isBundle && m.active),
                  onPicked: (v) => setState(() => _code = v),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _qty,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantity *'),
                  onChanged: (_) => setState(() {}),
                ),
                if (b != null) ...[
                  const SizedBox(height: 16),
                  const Text('Items to pick',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  for (final e in b.parts.entries)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(children: [
                        Expanded(child: Text(e.key)),
                        Text(
                            '${qtyText(e.value * q)} of '
                            '${d.all[e.key] == null ? 0 : qtyText(availableOf(d.all[e.key]!, d.blocked))}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  if (can == null)
                    const ErrorBox(['Count the stock of the parts first'])
                  else if (q > can)
                    ErrorBox(['Only ${qtyText(can)} can be packed now']),
                ],
              ]),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        BusyButton(
          label: 'Create job',
          onPressed: b == null || !whole || !enough
              ? null
              : () async {
                  await createKitJob(_code, q);
                  if (context.mounted) Navigator.pop(context);
                },
        ),
      ],
    );
  }
}
