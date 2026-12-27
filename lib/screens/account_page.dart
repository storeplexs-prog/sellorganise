import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../password_age.dart';
import '../team.dart';
import '../ui.dart';
import '../widgets.dart';
import 'business_page.dart';

const _parts = [
  ('My profile', Icons.person_outline),
  ('Business details', Icons.storefront_outlined),
  ('Change password', Icons.lock_reset),
  ('My plan', Icons.workspace_premium_outlined),
];

/// The signed-in person's own pages.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  String _at = _parts.first.$1;

  Future<void> _logout() async {
    final nav = Navigator.of(context);
    await FirebaseAuth.instance.signOut();
    nav.popUntil((r) => r.isFirst);
  }

  Widget _content() => switch (_at) {
        'Business details' => const BusinessForm(),
        'Change password' =>
          NewPasswordScreen(asked: true, onDone: () {
            toast(context, 'Password changed');
            setState(() => _at = _parts.first.$1);
          }),
        'My plan' => const _Plan(),
        _ => const _Profile(),
      };

  Widget _menu() => Card(
        margin: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (name, icon) in _parts)
            ListTile(
              leading: Icon(icon),
              title: Text(name),
              selected: _at == name,
              selectedTileColor: AppColors.mint,
              onTap: () => setState(() => _at = name),
            ),
          ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Logout'),
              onTap: _logout),
        ]),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('My Account')),
        body: LayoutBuilder(
          builder: (context, box) => box.maxWidth >= 800
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 260, child: _menu()),
                  Expanded(child: _content()),
                ])
              : Column(children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      for (final (name, _) in _parts)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                              label: Text(name),
                              selected: _at == name,
                              onSelected: (_) => setState(() => _at = name)),
                        ),
                      ActionChip(
                          label: const Text('Logout'), onPressed: _logout),
                    ]),
                  ),
                  Expanded(child: _content()),
                ]),
        ),
      );
}

class _Profile extends StatefulWidget {
  const _Profile();

  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  final _name = TextEditingController(text: me?.name ?? '');

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return toast(context, 'Enter your name');
    try {
      await memberRef(me!.email).update({'name': name});
      me = await loadMe();
      if (mounted) toast(context, 'Saved');
    } catch (e) {
      if (mounted) toast(context, 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    // Only an Admin may change team records.
    final edit = me?.isAdmin == true;
    return ListView(padding: const EdgeInsets.all(16), children: [
      TextField(
          controller: _name,
          readOnly: !edit,
          decoration: const InputDecoration(labelText: 'Name')),
      const SizedBox(height: 12),
      TextFormField(
          initialValue: FirebaseAuth.instance.currentUser?.email ?? '',
          readOnly: true,
          decoration: const InputDecoration(labelText: 'Email')),
      const SizedBox(height: 12),
      TextFormField(
          initialValue: me?.isOwner == true ? 'Owner' : (me?.role ?? ''),
          readOnly: true,
          decoration: const InputDecoration(labelText: 'Role')),
      const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.verified_user_outlined, color: AppColors.green),
        title: Text('Two-step login'),
        subtitle: Text('A code by email is asked at login. It is always on.'),
      ),
      if (edit) FilledButton(onPressed: _save, child: const Text('Update')),
    ]);
  }
}

class _Plan extends StatelessWidget {
  const _Plan();

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Your own app',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        const Text(
            'SellOrganise belongs to you: no plan, no credits. Google bills the database use of your Firebase project.'),
        const SizedBox(height: 12),
        for (final p in ['Flipkart', 'Amazon', 'Meesho', 'Shopify'])
          ListTile(
            dense: true,
            title: Text(p),
            trailing: const Text('₹0 per order',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
      ]);
}
