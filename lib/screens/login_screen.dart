import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../otp.dart';
import '../ui.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _msg;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      await action();
    } on FirebaseAuthException catch (e) {
      setState(() => _msg = e.message ?? e.code);
    } catch (e) {
      setState(() => _msg = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _form() {
    final auth = FirebaseAuth.instance;
    Future<void> signIn() => _run(() => auth.signInWithEmailAndPassword(
        email: _email.text.trim(), password: _pass.text));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Welcome back',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text('Sign in to run all your seller accounts.',
            style: TextStyle(color: AppColors.muted)),
        const SizedBox(height: 26),
        const Text('Email', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
              hintText: 'you@business.com',
              prefixIcon: Icon(Icons.mail_outline)),
        ),
        const SizedBox(height: 14),
        const Text('Password', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        TextField(
          controller: _pass,
          obscureText: _hide,
          onSubmitted: (_) => signIn(),
          decoration: InputDecoration(
            hintText: 'Your password',
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _hide = !_hide),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _busy
                ? null
                : () => _run(() async {
                      final r = await mailService(
                          {'action': 'reset', 'email': _email.text.trim()},
                          withToken: false);
                      setState(() => _msg = r['ok'] == true
                          ? 'If this email has a login, a reset link was sent from sellorganise@gmail.com.'
                          : '${r['error']}');
                    }),
            child: const Text('Forgot password?'),
          ),
        ),
        const SizedBox(height: 6),
        FilledButton(
          onPressed: _busy ? null : signIn,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white))
              : const Text('Sign in'),
        ),
        const SizedBox(height: 14),
        const Text('No login yet? Ask the owner to add you.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
        if (_msg != null)
          Container(
            margin: const EdgeInsets.only(top: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.mint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(_msg!, textAlign: TextAlign.center),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 900;
        final formCard = ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: _form(),
        );
        if (!wide) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(children: [
                    LogoMark(size: 40),
                    SizedBox(width: 10),
                    Text('SellOrganise',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 36),
                  formCard,
                ],
              ),
            ),
          );
        }
        return Row(children: [
          Expanded(
            flex: 5,
            child: Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.all(44),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppColors.ink, Color(0xFF0F3B33)],
                ),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    LogoMark(size: 44),
                    SizedBox(width: 12),
                    Text('SellOrganise',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800)),
                  ]),
                  Spacer(),
                  Text('Every channel.\nOne calm place.',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 40,
                          height: 1.15,
                          fontWeight: FontWeight.w800)),
                  SizedBox(height: 16),
                  Text(
                      'Plan your day, dispatch orders, track returns, stock and profit for Flipkart, Amazon, Meesho, Etsy and Shopify.',
                      style: TextStyle(color: Colors.white70, fontSize: 15)),
                  SizedBox(height: 28),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    _Feature(Icons.event_note_outlined, 'Daily plan'),
                    _Feature(Icons.local_shipping_outlined, 'Orders & RTO'),
                    _Feature(Icons.inventory_2_outlined, 'Stock'),
                    _Feature(Icons.account_balance_wallet_outlined, 'Profit'),
                  ]),
                  Spacer(),
                  Text('Works on PC and Android · data synced live',
                      style: TextStyle(color: Colors.white38, fontSize: 12)),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: Center(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(32), child: formCard),
            ),
          ),
        ]);
      }),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: const Color(0xFF34D399), size: 16),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(color: Colors.white)),
      ]),
    );
  }
}
