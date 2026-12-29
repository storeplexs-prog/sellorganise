import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../app_lock.dart';
import '../data.dart';
import '../team.dart';
import '../ui.dart';
import '../usb_print.dart';
import '../widgets.dart';
import 'team_screen.dart';
import '../trash.dart';
import 'trash_screen.dart';
import 'api_screen.dart';
import 'backup_page.dart';
import 'account_page.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _clear(BuildContext context) async {
    final ok = await confirm(context,
        'Clear all master SKUs, channel SKU links, stock, shelves, kits and upload history? Orders, labels and P&L stay. Cleared records go to the Recycle bin.');
    if (!ok || !context.mounted) return;
    toast(context, 'Clearing… keep this page open.');
    try {
      final count = await clearCatalog();
      if (context.mounted) toast(context, 'Cleared $count records.');
    } catch (e) {
      if (context.mounted) toast(context, 'Stopped: $e. Press it again.');
    }
  }

  Future<void> _rename(BuildContext context, Doc? doc, int order) async {
    final out = await showRecordForm(
      context,
      title: doc == null ? 'New account' : 'Edit account',
      fields: const [FieldSpec('name', 'Account name', required: true)],
      initial: doc?.data(),
      onDelete: doc == null ? null : () => trashDocs([doc.reference]),
    );
    if (out == null) return;
    final name = '${out['name']}'.trim();
    if (name.isEmpty) return;
    if (doc == null) {
      final same = await col('accounts').where('name', isEqualTo: name).get();
      if (same.docs.isNotEmpty) {
        if (context.mounted) toast(context, '$name is already there');
        return;
      }
      await col('accounts').add({'name': name, 'order': order});
    } else {
      await renameAccount(s(doc.data()?['name']), name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: QueryList(
        query: col('accounts').orderBy('order'),
        builder: (context, docs) => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(user?.email ?? 'Signed in'),
                subtitle: Text(me?.isOwner == true ? 'Company admin' : (me?.role ?? '')),
                trailing: TextButton(
                  onPressed: () async {
                    await FirebaseAuth.instance.signOut();
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: const Text('Sign out'),
                ),
              ),
            ),
            if (me?.isAdmin == true)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.admin_panel_settings_outlined,
                      color: AppColors.violet),
                  title: const Text('Team & logins'),
                  subtitle: const Text(
                      'Add people, set Admin / Staff, switch logins on or off'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const TeamScreen())),
                ),
              ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.storefront_outlined),
                title: const Text('My Account'),
                subtitle:
                    const Text('Profile, business details, password, plan'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const AccountPage())),
              ),
            ),
            // Android only, like the fingerprint.
            if (Fingerprint.possible)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.usb_rounded),
                  title: const Text('USB printer'),
                  subtitle: const Text('Label size, darkness, test print'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const UsbPrinterPage())),
                ),
              ),
            if (Fingerprint.possible) Card(
              child: ListTile(
                leading: const Icon(Icons.pin_outlined),
                title: const Text('App lock'),
                subtitle: const Text('Change the PIN or fingerprint unlock'),
                trailing: const Icon(Icons.chevron_right),
                onTap: AppLock.changePin,
              ),
            ),
            if (canSee('Channels'))
              Card(
                child: ListTile(
                  leading: const Icon(Icons.api_outlined),
                  title: const Text('API connections'),
                  subtitle: const Text('Connect seller accounts'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const ApiScreen())),
                ),
              ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.restore_from_trash_outlined),
                title: const Text('Recycle bin'),
                subtitle: const Text('Restore anything deleted by mistake'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const TrashScreen())),
              ),
            ),
            if (canSee('Backup & restore'))
              Card(
                child: ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Backup & restore'),
                  subtitle: const Text('One locked file with all your records'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const BackupPage())),
                ),
              ),
            if (canSee('Clear data'))
              Card(
                child: ListTile(
                  leading: const Icon(Icons.delete_sweep_outlined,
                      color: AppColors.red),
                  title: const Text('Clear inventory & listings'),
                  subtitle: const Text(
                      'Master SKUs, channel SKU links, stock and shelves. Orders stay.'),
                  onTap: () => _clear(context),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
              child: Row(children: [
                Expanded(
                  child: Text('Seller accounts',
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                TextButton.icon(
                  onPressed: () => _rename(context, null, docs.length),
                  icon: const Icon(Icons.add),
                  label: const Text('Add'),
                ),
              ]),
            ),
            Card(
              child: Column(children: [
                for (final d in docs)
                  ListTile(
                    leading: const Icon(Icons.storefront_outlined),
                    title: Text(s(d.data()['name'])),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _rename(context, d, n(d.data()['order']).toInt()),
                  ),
              ]),
            ),
            const SizedBox(height: 16),
            const Center(child: Text('SellOrganise v1.0')),
          ],
        ),
      ),
    );
  }
}
