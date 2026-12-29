import 'package:flutter/material.dart';

import '../otp.dart';
import '../widgets.dart';

/// Syncing runs by itself; this asks for one right now.
class SyncNowButton extends StatefulWidget {
  const SyncNowButton({super.key});

  @override
  State<SyncNowButton> createState() => _SyncNowButtonState();
}

class _SyncNowButtonState extends State<SyncNowButton> {
  bool _busy = false;

  Future<void> _sync() async {
    setState(() => _busy = true);
    final r = await mailService({'action': 'api_check'});
    if (!mounted) return;
    setState(() => _busy = false);
    toast(context, r['ok'] == true ? 'Synced just now' : '${r['error']}');
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: _busy ? null : _sync,
        icon: _busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.sync, size: 18),
        label: Text(_busy ? 'Syncing…' : 'Sync now'),
      );
}
