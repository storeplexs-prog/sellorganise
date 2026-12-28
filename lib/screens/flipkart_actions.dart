import 'package:flutter/material.dart';

import '../data.dart';
import '../popup.dart';
import '../team.dart';
import '../otp.dart' show mailService;
import '../widgets.dart';
import '../listing_photo.dart';

/// Asks first, then cancels the order on Flipkart.
Future<void> cancelOnFlipkart(
    BuildContext context, String account, String orderId) async {
  if (!canSee('Cancel orders')) {
    showPopup(context, 'Ask your admin for Cancel orders access.', wrong: true);
    return;
  }
  final reason = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
            title: Text('Cancel $orderId on Flipkart?'),
            children: [
              const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24),
                  child: Text('This cannot be undone, and Flipkart counts it '
                      'against your seller rating. Choose the reason to '
                      'cancel now.')),
              for (final (value, label) in const [
                ('not_enough_inventory', 'Not enough stock'),
                ('cannot_procure_item', 'Cannot get the item'),
              ])
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(c, value),
                    child: Text('Cancel order: $label')),
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Keep the order')),
            ],
          ));
  if (reason == null || !context.mounted) return;
  toast(context, 'Cancelling on Flipkart…');
  var line = 'Cancelled on Flipkart. The app shows it within 5 minutes.';
  try {
    final r = await mailService({
      'action': 'api_fk_cancel',
      'account': account,
      'orderIds': [orderId],
      'reason': reason,
    });
    if (r['ok'] != true) line = '${r['error']}';
  } catch (e) {
    line = '$e';
  }
  if (context.mounted) toast(context, line);
}

/// Shows one SKU's price on Flipkart and changes it.
Future<void> showPriceDialog(
        BuildContext context, String account, String sku) =>
    showDialog<void>(
        context: context, builder: (_) => _Price(account, sku));

class _Price extends StatefulWidget {
  const _Price(this.account, this.sku);
  final String account, sku;

  @override
  State<_Price> createState() => _PriceState();
}

class _PriceState extends State<_Price> {
  late final _sku = TextEditingController(text: widget.sku);
  final _mrp = TextEditingController();
  final _price = TextEditingController();

  /// The listing whose price is on screen, once found.
  Map? _now;
  bool _busy = false;
  String _note = '';

  @override
  void initState() {
    super.initState();
    if (widget.sku.isNotEmpty) _ask(const {});
  }

  Future<void> _ask(Map<String, Object?> more) async {
    setState(() {
      _busy = true;
      _note = '';
    });
    try {
      final r = await mailService({
        'action': 'api_fk_price',
        'account': widget.account,
        'sku': _sku.text.trim(),
        ...more,
      });
      if (r['ok'] != true) throw '${r['error']}';
      _now = r;
      _mrp.text = '${n(r['mrp']).toInt()}';
      _price.text = '${n(r['price']).toInt()}';
      if (r['changed'] == true) _note = 'Price sent to Flipkart.';
    } catch (e) {
      _note = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save() async {
    final mrp = int.tryParse(_mrp.text.trim());
    final price = int.tryParse(_price.text.trim());
    if (mrp == null || price == null || price <= 0 || price > mrp) {
      setState(
          () => _note = 'Use whole rupees, with the price not above the MRP.');
      return;
    }
    if (!await confirm(
        context,
        'Change ${_now!['sku']} on Flipkart to ₹$price (MRP ₹$mrp)? '
        'Buyers see this price.')) {
      return;
    }
    if (mounted) await _ask({'mrp': mrp, 'price': price});
  }

  Widget _box(TextEditingController c, String label, {bool number = false}) =>
      Padding(
          padding: const EdgeInsets.only(top: 10),
          child: TextField(
              controller: c,
              keyboardType: number ? TextInputType.number : null,
              decoration: InputDecoration(labelText: label)));

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Change price'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_busy) const LinearProgressIndicator(),
              Text(widget.account),
              TextField(
                  controller: _sku,
                  onChanged: (_) => setState(() => _now = null),
                  decoration: const InputDecoration(labelText: 'Channel SKU')),
              if (_now != null) ...[
                const SizedBox(height: 8),
                Row(children: [
                  ListingPhoto(widget.account, _sku.text.trim(), size: 72),
                  const SizedBox(width: 12),
                  Expanded(child: Text('${_now!['title']}')),
                ]),
                _box(_mrp, 'MRP ₹', number: true),
                _box(_price, 'Selling price ₹', number: true),
              ],
              if (_note.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(_note)),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
          FilledButton(
              onPressed: _busy
                  ? null
                  : _now == null
                      ? () => _ask(const {})
                      : _save,
              child: Text(_now == null ? 'Show price' : 'Change on Flipkart')),
        ],
      );
}
