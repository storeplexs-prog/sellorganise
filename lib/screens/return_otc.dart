import 'dart:convert';

import 'package:flutter/material.dart';

import '../data.dart';
import '../label_docs.dart' show savePdf;
import '../otp.dart' show mailService;
import '../ui.dart';

/// Flipkart's return handover codes, the same ones Seller Hub shows.
/// [end] shows the executives at your place and gives the closing OTP.
Future<void> showReturnOtc(BuildContext context, {required bool end}) =>
    showDialog<void>(
        context: context, builder: (_) => _OtcDialog(end: end));

/// The code to give the courier who picks up new orders.
Future<void> showPickupOtc(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => const _OtcDialog(end: false, pickup: true));

class _OtcDialog extends StatefulWidget {
  const _OtcDialog({required this.end, this.pickup = false});
  final bool end, pickup;

  @override
  State<_OtcDialog> createState() => _OtcDialogState();
}

class _OtcDialogState extends State<_OtcDialog> {
  bool _busy = false;

  /// Flipkart account -> what it answered.
  final _rows = <String, List<Map>>{};
  final _notes = <String>[];
  final _codes = <String, String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _rows.clear();
      _notes.clear();
    });
    try {
      final list = await mailService({'action': 'api_list'});
      if (list['ok'] != true) throw '${list['error']}';
      final accounts = {
        for (final a in list['list'] as List)
          if (s((a as Map)['portal']) == 'Flipkart') s(a['account'])
      };
      if (accounts.isEmpty) _notes.add('Add your Flipkart API in Channels.');
      for (final a in accounts) {
        final r = await mailService({
          'action': widget.pickup
              ? 'api_fk_otc_pickup'
              : widget.end
                  ? 'api_fk_otc_tasks'
                  : 'api_fk_otc_start',
          'account': a,
        });
        if (r['ok'] != true) {
          _notes.add('$a: ${r['error']}');
        } else if ((r['list'] as List).isEmpty) {
          _notes.add('$a: no delivery boy waiting');
        } else {
          _rows[a] = (r['list'] as List).cast<Map>();
        }
      }
    } catch (e) {
      _notes.add('$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _end(String account, Map fe) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text('Close handover of ${fe['name']}?'),
              content: const Text('Do this only when every parcel is scanned '
                  'and with you. Scanning cannot be restarted after this.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Get End OTP')),
              ],
            ));
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    var line = '';
    try {
      final r = await mailService({
        'action': 'api_fk_otc_end',
        'account': account,
        'feId': fe['feId'],
        'taskId': fe['taskId'],
      });
      line = r['ok'] == true
          ? 'End OTP ${r['otc']}  (${r['scanned']} parcels)'
          : '${r['error']}';
    } catch (e) {
      line = '$e';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _codes['${fe['feId']}'] = line;
      });
    }
  }

  Future<void> _manifest(String account, Map fe) async {
    setState(() => _busy = true);
    try {
      final r = await mailService({
        'action': 'api_fk_manifest',
        'account': account,
        'vendor': fe['name'],
        'locationId': fe['locationId'],
        'isMps': fe['isMps'],
        'after': fe['after'],
        'before': fe['before'],
      });
      if (r['ok'] != true) throw '${r['error']}';
      if (mounted) {
        await savePdf(
            context,
            'manifest-${fe['name']}-${DateTime.now().millisecondsSinceEpoch}.pdf',
            base64Decode('${r['pdf']}'));
      }
    } catch (e) {
      _notes.add('$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  String _until(dynamic ms) {
    if (n(ms) <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(n(ms).toInt());
    return ' · valid till ${d.hour}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.pickup
            ? 'Pickup OTP'
            : widget.end
                ? 'Returns OTP'
                : 'Start OTC'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_busy) const LinearProgressIndicator(),
              for (final e in _rows.entries)
                for (final fe in e.value)
                  ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(widget.pickup
                        ? '${fe['name']}'
                        : '${fe['name']} · ${fe['partner']}'),
                    subtitle: Text(widget.end
                        ? '${e.key} · ${fe['status']}'
                            '${_codes['${fe['feId']}'] == null ? '' : '\n${_codes['${fe['feId']}']}'}'
                        : widget.pickup
                            ? '${e.key} · ${fe['count']} parcels'
                            : '${e.key}${_until(fe['expiry'])}'),
                    trailing: widget.end
                        ? OutlinedButton(
                            onPressed:
                                _busy ? null : () => _end(e.key, fe),
                            child: const Text('End OTP'))
                        : SelectableText(
                            '${fe['otc']}'.isEmpty
                                ? 'No OTP yet'
                                : '${fe['otc']}',
                            style: TextStyle(
                                fontSize: '${fe['otc']}'.isEmpty ? 14 : 26,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary)),
                  ),
                  if (widget.pickup)
                    Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                            onPressed:
                                _busy ? null : () => _manifest(e.key, fe),
                            icon: const Icon(Icons.receipt_long_outlined,
                                size: 18),
                            label: const Text('Manifest PDF'))),
                  ],
              for (final t in _notes)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(t)),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: _busy ? null : _load, child: const Text('Refresh')),
          FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
        ],
      );
}
