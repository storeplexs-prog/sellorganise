import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _rename(BuildContext context, Doc? doc, int order) async {
    final out = await showRecordForm(
      context,
      title: doc == null ? 'New account' : 'Edit account',
      fields: const [FieldSpec('name', 'Account name', required: true)],
      initial: doc?.data(),
      onDelete: doc == null ? null : () => doc.reference.delete(),
    );
    if (out == null) return;
    if (doc == null) {
      await col('accounts').add({'name': out['name'], 'order': order});
    } else {
      await doc.reference.update({'name': out['name']});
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
                trailing: TextButton(
                  onPressed: () async {
                    await FirebaseAuth.instance.signOut();
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: const Text('Sign out'),
                ),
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
