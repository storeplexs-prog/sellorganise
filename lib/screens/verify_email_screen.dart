import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../ui.dart';

/// Shown after login until the user confirms their email address.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  String? _msg;
  bool _busy = false;
  Timer? _poll;

  User? get _user => FirebaseAuth.instance.currentUser;

  @override
  void initState() {
    super.initState();
    _send(first: true);
    // Check every 5 seconds whether the link was clicked.
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _check(quiet: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _send({bool first = false}) async {
    setState(() => _busy = true);
    try {
      await _user?.sendEmailVerification();
      setState(() => _msg = first
          ? 'We sent a verification link to ${_user?.email}.'
          : 'Sent again. Check inbox and spam.');
    } on FirebaseAuthException catch (e) {
      setState(() => _msg = e.code == 'too-many-requests'
          ? 'A link was sent recently. Please wait a minute, then try again.'
          : (e.message ?? e.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check({bool quiet = false}) async {
    await _user?.reload();
    if (!quiet && mounted && !(_user?.emailVerified ?? false)) {
      setState(() => _msg = 'Not verified yet. Click the link in the email first.');
    }
  }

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
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                          color: AppColors.mint, shape: BoxShape.circle),
                      child: const Icon(Icons.mark_email_read_outlined,
                          color: AppColors.primaryDark, size: 28),
                    ),
                    const SizedBox(height: 18),
                    const Text('Verify your email',
                        style: TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text(
                        'Open the email we sent to ${_user?.email ?? 'you'} and click the link. This page opens the app by itself once you are verified.',
                        style: const TextStyle(color: AppColors.muted)),
                    const SizedBox(height: 22),
                    FilledButton(
                      onPressed: _busy ? null : () => _check(),
                      child: const Text("I've verified"),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: _busy ? null : () => _send(),
                      child: const Text('Send the link again'),
                    ),
                    TextButton(
                      onPressed: () => FirebaseAuth.instance.signOut(),
                      child: const Text('Use another account'),
                    ),
                    if (_msg != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_msg!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: AppColors.muted)),
                      ),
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
