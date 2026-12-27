import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'team.dart';
import 'ui.dart';

/// A password must be changed after this many days.
const int passwordDays = 365;

bool passwordTooOld(DateTime? changed, DateTime now) =>
    changed != null && now.difference(changed).inDays >= passwordDays;

DocumentReference<Map<String, dynamic>> _ageRef(String uid) =>
    FirebaseFirestore.instance.collection('pwage').doc(uid);

/// True when the signed-in person must choose a new password. The year is
/// counted from the first login after this check was added.
Future<bool> passwordExpired() async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return false;
  try {
    final d = await _ageRef(uid).get(const GetOptions(source: Source.server));
    if (!d.exists) {
      await _ageRef(uid).set({'at': FieldValue.serverTimestamp()});
      return false;
    }
    final at = d.data()?['at'];
    return passwordTooOld(
        at is Timestamp ? at.toDate() : null, DateTime.now());
  } catch (_) {
    // Offline: check again at the next login.
    return false;
  }
}

class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen(
      {super.key, required this.onDone, this.asked = false});

  /// The person opened this to change it, rather than being made to.
  final bool asked;
  final VoidCallback onDone;

  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _again = TextEditingController();
  String? _msg;
  bool _busy = false;

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final weak = weakPassword(_new.text);
    final problem = weak ??
        (_new.text == _old.text
            ? 'Choose a password different from the old one.'
            : _new.text != _again.text
                ? 'The two new passwords do not match.'
                : null);
    if (problem != null) {
      setState(() => _msg = problem);
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final u = FirebaseAuth.instance.currentUser!;
      await u.reauthenticateWithCredential(EmailAuthProvider.credential(
          email: u.email!, password: _old.text));
      await u.updatePassword(_new.text);
      await _ageRef(u.uid).set({'at': FieldValue.serverTimestamp()});
      _old.clear();
      _new.clear();
      _again.clear();
      widget.onDone();
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _msg = e.code == 'wrong-password' || e.code == 'invalid-credential'
              ? 'The old password is not correct.'
              : (e.message ?? e.code);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _msg = '$e';
        });
      }
    }
  }

  Widget _field(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
            controller: c,
            obscureText: true,
            decoration: InputDecoration(labelText: label)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                        widget.asked
                            ? 'Change password'
                            : 'Choose a new password',
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    if (!widget.asked)
                      const Text('Your password is more than a year old.',
                          style: TextStyle(color: AppColors.muted)),
                    _field(_old, 'Old password'),
                    _field(_new, 'New password (12+, capital, number, symbol)'),
                    _field(_again, 'New password again'),
                    if (_msg != null) ...[
                      const SizedBox(height: 10),
                      Text(_msg!,
                          style: const TextStyle(color: AppColors.amber)),
                    ],
                    const SizedBox(height: 18),
                    FilledButton(
                        onPressed: _busy ? null : _save,
                        child: const Text('Save new password')),
                    if (!widget.asked)
                      TextButton(
                          onPressed: () => FirebaseAuth.instance.signOut(),
                          child: const Text('Sign out')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
