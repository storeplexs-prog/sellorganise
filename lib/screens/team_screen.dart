import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../team.dart';
import '../otp.dart';
import '../popup.dart';
import '../ui.dart';
import '../widgets.dart';

/// Admin panel: add team members, set roles, switch logins on/off.
class TeamScreen extends StatelessWidget {
  const TeamScreen({super.key});

  Future<void> _add(BuildContext context) async {
    final out = await showRecordForm(
      context,
      title: 'Add team member',
      fields: const [
        FieldSpec('name', 'Name', required: true),
        FieldSpec('email', 'Email', required: true),
        FieldSpec('role', 'Role', type: FieldType.choice, options: roles),
        FieldSpec('password', 'Temporary password (12+, with capital, number, symbol)',
            required: true),
      ],
      initial: const {'role': 'Staff'},
      check: (out) => !s(out['email']).contains('@')
          ? 'Please enter a valid email.'
          : weakPassword(s(out['password'])),
    );
    if (out == null || !context.mounted) return;
    final email = s(out['email']).trim();
    final pass = s(out['password']);
    try {
      final note = await createMember(
          name: s(out['name']),
          email: email,
          role: s(out['role']),
          password: pass);
      if (context.mounted) toast(context, note);
      // Choose right away what the new person can use.
      if (context.mounted && s(out['role']) == 'Staff') {
        final picked = await _pickParts(context, null);
        if (picked != null) await memberRef(email).update({'parts': picked});
      }
    } on FirebaseAuthException catch (e) {
      if (context.mounted) {
        showPopup(context, e.message ?? e.code, wrong: true);
      }
    } catch (e) {
      if (context.mounted) toast(context, 'Could not add: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = me?.isAdmin ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Team & logins')),
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(
              onPressed: () => _add(context),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add member'),
            )
          : null,
      body: QueryList(
        query: col('members').orderBy('email'),
        builder: (context, docs) {
          final active = docs.where((d) => d.data()['active'] == true).length;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppCard(
                        title: 'Who can use SellOrganise',
                        subtitle:
                            '$active active · ${docs.length - active} switched off',
                        child: const Text(
                          'Only people on this list can see your data. New members get an email to verify their address before first use. Admins see everything. For Staff, choose their parts from the menu of each person.',
                          style: TextStyle(color: AppColors.muted),
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final d in docs) _MemberTile(doc: d, canEdit: isAdmin),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({required this.doc, required this.canEdit});
  final Doc doc;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final m = doc.data();
    final email = s(m['email']);
    final name = s(m['name']).isEmpty ? email : s(m['name']);
    final role = s(m['role']);
    final on = m['active'] == true;
    final isOwner = email == ownerEmail;
    final isSelf = email == me?.email;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          CircleAvatar(
            backgroundColor: on ? AppColors.mint : AppColors.border,
            child: Text(name[0].toUpperCase(),
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: on ? AppColors.primaryDark : AppColors.muted)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 8),
                  Pill(isOwner ? 'Company admin' : role,
                      role == 'Admin' || isOwner ? AppColors.violet : AppColors.blue),
                  if (isSelf) ...[
                    const SizedBox(width: 6),
                    const Pill('You', AppColors.green),
                  ],
                ]),
                Text(email,
                    style:
                        const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                if (role == 'Staff' && !isOwner)
                  Text(
                      m['parts'] is List
                          ? 'Parts: ${(m['parts'] as List).join(', ')}'
                          : 'Parts: all',
                      style: const TextStyle(
                          fontSize: 12.5, color: AppColors.muted)),
              ],
            ),
          ),
          if (canEdit && !isOwner) ...[
            Switch(
              value: on,
              onChanged: (v) async {
                if (!v &&
                    !await confirm(context, 'Switch off $email? They will lose access right away.')) {
                  return;
                }
                await doc.reference.update({'active': v});
              },
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'parts':
                    final picked = await _pickParts(context, m['parts']);
                    if (picked != null) {
                      await doc.reference.update({'parts': picked});
                    }
                  case 'admin':
                    await doc.reference.update({'role': 'Admin'});
                  case 'staff':
                    await doc.reference.update({'role': 'Staff'});
                  case 'rename':
                    final out = await showRecordForm(context,
                        title: 'Rename',
                        fields: const [FieldSpec('name', 'Name', required: true)],
                        initial: {'name': s(m['name'])});
                    if (out != null) {
                      await doc.reference.update({'name': s(out['name'])});
                    }
                  case 'reset':
                    try {
                      final r = await mailService(
                          {'action': 'reset', 'email': email},
                          withToken: false);
                      if (context.mounted) {
                        toast(context, r['ok'] == true
                            ? 'Password reset email sent to $email'
                            : '${r['error']}');
                      }
                    } on FirebaseAuthException catch (e) {
                      if (context.mounted) toast(context, e.message ?? e.code);
                    }
                  case 'welcome':
                    final r = await mailService({
                      'action': 'invite',
                      'email': email,
                      'name': s(m['name']),
                    });
                    if (context.mounted) {
                      toast(context, r['ok'] == true
                          ? 'Welcome email sent to $email'
                          : '${r['error']}');
                    }
                  case 'remove':
                    if (!await confirm(context,
                        'Remove $email? Their login is deleted and they lose access right away.')) {
                      return;
                    }
                    final r = await mailService({'action': 'remove', 'email': email});
                    await doc.reference.delete();
                    if (context.mounted) {
                      toast(context, r['ok'] == true
                          ? '$email removed'
                          : 'Removed from team. Login delete failed: ${r['error']}');
                    }
                }
              },
              itemBuilder: (_) => [
                if (role == 'Staff')
                  const PopupMenuItem(
                      value: 'parts', child: Text('Choose parts')),
                if (role != 'Admin')
                  const PopupMenuItem(value: 'admin', child: Text('Make Admin')),
                if (role != 'Staff')
                  const PopupMenuItem(value: 'staff', child: Text('Make Staff')),
                const PopupMenuItem(value: 'rename', child: Text('Rename')),
                const PopupMenuItem(
                    value: 'reset', child: Text('Send password reset email')),
                const PopupMenuItem(
                    value: 'welcome', child: Text('Send welcome email again')),
                const PopupMenuDivider(),
                const PopupMenuItem(
                    value: 'remove',
                    child: Text('Remove user',
                        style: TextStyle(color: Colors.red))),
              ],
            ),
          ] else if (!on)
            const Pill('Off', AppColors.muted),
        ]),
      ),
    );
  }
}

/// Tick list of the app's parts. Null = cancelled.
Future<List<String>?> _pickParts(BuildContext context, Object? now) {
  final picked = <String>{
    if (now is List) ...now.map((p) => '$p') else ...appParts
  };
  return showDialog<List<String>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('What can this person use?'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final section in partSections.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(section.key,
                        style: const TextStyle(fontWeight: FontWeight.w800))),
              ),
              for (final p in section.value)
                CheckboxListTile(
                  dense: true,
                  title: Text(p),
                  value: picked.contains(p),
                  onChanged: (v) =>
                      set(() => v == true ? picked.add(p) : picked.remove(p)),
                ),
            ],
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, [
                    for (final p in [...appParts, ...grantParts])
                      if (picked.contains(p)) p
                  ]),
              child: const Text('Save')),
        ],
      ),
    ),
  );
}
