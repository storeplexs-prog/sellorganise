import 'package:flutter/material.dart';

import '../../ims/logic.dart';
import '../../ims/store.dart';
import '../../ui.dart';
import '../../widgets.dart';
import 'common.dart';

/// Update Inventory: one stock change by hand.
class UpdatePage extends StatelessWidget {
  const UpdatePage(this.d, {super.key, required this.go});
  final ImsData d;
  final ValueChanged<String> go;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(children: [
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: EntryForm(d),
                  ),
                ),
                const SizedBox(height: 12),
                AttentionRow(
                  icon: Icons.upload_file,
                  color: AppColors.primary,
                  title: 'Many SKUs? Update with Excel',
                  text: 'Download the sheet, fill quantity, upload it back',
                  onTap: () => go('Update Inventory Stock'),
                ),
              ]),
            ),
          ),
        ],
      );
}

class EntryForm extends StatefulWidget {
  const EntryForm(this.d, {super.key, this.code = '', this.onSaved});
  final ImsData d;
  final String code;
  final VoidCallback? onSaved;

  @override
  State<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<EntryForm> {
  AdjType _type = AdjType.add;
  late String _code = widget.code;
  String _shelf = '';
  String _to = '';
  bool _good = true;
  final _qty = TextEditingController();
  final _note = TextEditingController();
  List<String> _errors = const [];

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final q = parseNum(_qty.text);
    if (_code.isEmpty || q == null) {
      setState(() => _errors = [
            _code.isEmpty ? 'Choose a master SKU' : 'Enter the quantity'
          ]);
      return;
    }
    final m = widget.d.all[_code];
    final plan = planEntries([
      Entry(_type, _code, q,
          shelf: _shelf.isEmpty && !(m?.isBundle ?? false)
              ? m?.homeShelf ?? ''
              : _shelf,
          toShelf: _to,
          good: _good,
          note: _note.text.trim()),
    ], widget.d.all);
    if (plan.errors.isNotEmpty) {
      setState(() => _errors = plan.errors);
      return;
    }
    if (plan.changes.isEmpty) {
      setState(() => _errors = ['Stock is already ${qtyText(q)}']);
      return;
    }
    await ensureNames('shelves', [_shelf, _to], widget.d.shelves);
    await saveChanges(plan.changes, 'Manual');
    if (!mounted) return;
    toast(context, '$_code: stock updated');
    setState(() {
      _errors = const [];
      _qty.clear();
      _note.clear();
    });
    widget.onSaved?.call();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final m = d.all[_code];
    final virtual = m != null && m.isBundle && !m.kit;
    final shelf = _shelf.isEmpty ? (m?.homeShelf ?? '') : _shelf;
    final can = m == null ? null : d.sellableOf(m);

    Widget two(Widget a, Widget b) => LayoutBuilder(
        builder: (_, box) => box.maxWidth < 380
            ? Column(children: [a, const SizedBox(height: 14), b])
            : Row(children: [
                Expanded(child: a),
                const SizedBox(width: 12),
                Expanded(child: b),
              ]));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.code.isEmpty ? 'New stock entry' : widget.code,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 14),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final t in AdjType.values)
            ChoiceChip(
              showCheckmark: false,
              label: Text(t.label),
              selected: t == _type,
              onSelected: (_) => setState(() => _type = t),
            ),
        ]),
        const SizedBox(height: 4),
        Text(
            switch (_type) {
              AdjType.add => 'New stock came in.',
              AdjType.remove => 'Stock went out, lost or sold.',
              AdjType.replace => 'You counted it. Save this exact number.',
              AdjType.stockTransfer => _good
                  ? 'Move good pieces to unsellable.'
                  : 'Move unsellable pieces back to good.',
              AdjType.shelfTransfer => 'Move pieces to another shelf.',
            },
            style: mutedSmall),
        const SizedBox(height: 16),
        if (widget.code.isEmpty) ...[
          PickField(
            label: 'Master SKU *',
            value: _code,
            // Bundles are not listed: their stock comes from their items.
            options: skuOptions(d,
                where: (m) => m.active && (!m.isBundle || m.kit)),
            onPicked: (v) => setState(() {
              _code = v;
              _shelf = '';
              _errors = const [];
            }),
          ),
          const SizedBox(height: 14),
        ],
        if (m != null) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: AppColors.bg, borderRadius: BorderRadius.circular(14)),
            child: Wrap(spacing: 16, runSpacing: 8, children: [
              Figure('Available', can == null ? '–' : qtyText(can)),
              if (!virtual) ...[
                Figure('On $shelf', qtyText(m.at(shelf, true))),
                Figure('Unsellable', qtyText(m.at(shelf, false))),
              ],
            ]),
          ),
          if (virtual)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                  'This is a bundle. Add / Remove changes the stock of its parts.',
                  style: mutedSmall),
            ),
          const SizedBox(height: 14),
        ],
        if (!virtual) ...[
          two(
            PickField(
              label: _type == AdjType.shelfTransfer ? 'From shelf' : 'Shelf',
              value: shelf,
              options: shelfOptions(d),
              allowNew: true,
              onPicked: (v) => setState(() => _shelf = v),
            ),
            _type == AdjType.shelfTransfer
                ? PickField(
                    label: 'To shelf *',
                    value: _to,
                    options: shelfOptions(d),
                    allowNew: true,
                    onPicked: (v) => setState(() => _to = v),
                  )
                : _typeDrop(),
          ),
          const SizedBox(height: 14),
        ],
        two(
          TextField(
            controller: _qty,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
                labelText: _type == AdjType.replace
                    ? 'Exact stock now *'
                    : 'Quantity *'),
            onSubmitted: (_) {},
          ),
          _type == AdjType.shelfTransfer || virtual
              ? _typeDrop()
              : const SizedBox.shrink(),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Comment (optional)'),
        ),
        ErrorBox(_errors),
        const SizedBox(height: 16),
        BusyButton(label: 'Save', onPressed: _save),
      ],
    );
  }

  Widget _typeDrop() => Drop<bool>(
        label: 'Inventory type',
        value: _good,
        items: const {true: 'Good', false: 'Unsellable'},
        onChanged: (v) => setState(() => _good = v),
      );
}
