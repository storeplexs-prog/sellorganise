import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../team.dart';
import '../data.dart';
import '../ims/backup.dart';
import '../ims/files.dart';
import '../widgets.dart';

/// Save every record to a locked file, and bring it back from that file.
class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  String _busy = '';

  Future<String?> _password({required bool twice}) => showDialog<String>(
      context: context, builder: (_) => _Password(twice: twice));

  Future<void> _run(Future<void> Function() job) async {
    try {
      await job();
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  void _say(String text) {
    if (mounted) setState(() => _busy = text);
  }

  Future<void> _backup() async {
    final password = await _password(twice: true);
    if (password == null) return;
    await _run(() async {
      final all = <String, Map<String, Object?>>{};
      for (final name in backupLists) {
        // Only an Admin can read everyone's expense entries.
        if (name == 'purchases' && me?.isAdmin != true) continue;
        _say('Reading $name…');
        final q = await col(name).get();
        // Amazon labels are not copied: they must not outlive their 30 days.
        all[name] = {
          for (final d in q.docs)
            if (name != 'labels' || d.data()['platform'] != 'Amazon')
              d.id: d.data()
        };
      }
      _say('Locking the file…');
      final file = await lockBackup(all, password);
      if (!mounted) return;
      await giveFile(context, 'sellorganise-${today()}.sobackup', file);
    });
  }

  Future<void> _restore() async {
    final picked = await openFile();
    if (picked == null || !mounted) return;
    final password = await _password(twice: false);
    if (password == null) return;
    await _run(() async {
      _say('Opening the file…');
      final all = await openBackup(await picked.readAsBytes(), password);
      final count = all.values.fold<int>(0, (a, v) => a + (v as Map).length);
      if (!mounted ||
          !await confirm(
              context,
              'Restore $count records from ${picked.name}? Records changed '
              'after this backup go back to how they were then. Nothing '
              'newer is deleted.')) {
        return;
      }
      for (final name in backupLists) {
        // Only an Admin may change the team.
        if ((name == 'members' || name == 'purchases') && me?.isAdmin != true) {
          continue;
        }
        final records = (all[name] as Map<String, dynamic>?) ?? const {};
        var done = 0;
        // Saved labels are big, so they go a few at a time.
        final step = name == 'labels' ? 5 : 100;
        final entries = records.entries.toList();
        for (var i = 0; i < entries.length; i += step) {
          final batch = db.batch();
          for (final e in entries.skip(i).take(step)) {
            batch.set(col(name).doc(e.key), e.value as Map<String, dynamic>);
            done++;
          }
          await batch.commit();
          _say('Restoring $name: $done of ${entries.length}');
        }
      }
      if (mounted) toast(context, 'Restored $count records');
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Backup & restore')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Text(
              'The backup is one locked file with all your records. Keep a '
              'copy in another place, such as a pen drive or another Google '
              'Drive. Without its password it cannot be opened.'),
          const SizedBox(height: 16),
          Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton.icon(
                onPressed: _busy.isEmpty ? _backup : null,
                icon: const Icon(Icons.lock_outline),
                label: const Text('Download backup')),
            OutlinedButton.icon(
                onPressed: _busy.isEmpty ? _restore : null,
                icon: const Icon(Icons.settings_backup_restore),
                label: const Text('Restore from a file')),
          ]),
          if (_busy.isNotEmpty) ...[
            const SizedBox(height: 20),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(_busy),
          ],
        ]),
      );
}

class _Password extends StatefulWidget {
  const _Password({required this.twice});
  final bool twice;

  @override
  State<_Password> createState() => _PasswordState();
}

class _PasswordState extends State<_Password> {
  final _first = TextEditingController(), _second = TextEditingController();
  String _error = '';

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _ok() {
    final p = _first.text;
    if (widget.twice && p.length < 8) {
      setState(() => _error = 'Use at least 8 characters');
    } else if (widget.twice && p != _second.text) {
      setState(() => _error = 'The two passwords differ');
    } else if (p.isNotEmpty) {
      Navigator.pop(context, p);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Backup password'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: _first,
              autofocus: true,
              obscureText: true,
              onSubmitted: (_) => _ok(),
              decoration: const InputDecoration(labelText: 'Password')),
          if (widget.twice) ...[
            const SizedBox(height: 8),
            TextField(
                controller: _second,
                obscureText: true,
                onSubmitted: (_) => _ok(),
                decoration: const InputDecoration(labelText: 'Again')),
          ],
          if (_error.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error, style: const TextStyle(color: Colors.red))),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(onPressed: _ok, child: const Text('OK')),
        ],
      );
}
