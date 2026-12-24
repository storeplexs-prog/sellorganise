import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'ui.dart';

/// Mail service (Google Apps Script running as sellorganise@gmail.com).
/// Sends login codes, welcome links and password-reset links.
const mailServiceUrl =
    'https://script.google.com/macros/s/AKfycby9JsKbf-Nmtc3QyAOhu8rddNAMwbgUV-jWKF9ruu4uIU2DhYNor-WZDvn0D0_PLPnX/exec';

/// Calls the mail service. Returns {ok: bool, error?: String}.
Future<Map<String, dynamic>> mailService(Map<String, dynamic> body,
    {bool withToken = true}) async {
  try {
    if (withToken) {
      body['idToken'] = await FirebaseAuth.instance.currentUser?.getIdToken();
    }
    var r = await http.post(Uri.parse(mailServiceUrl),
        headers: {'Content-Type': 'text/plain;charset=utf-8'},
        body: jsonEncode(body));
    // Apps Script answers POST with a redirect to the result.
    var hops = 0;
    while ((r.statusCode == 302 || r.statusCode == 303) && hops++ < 3) {
      final loc = r.headers['location'];
      if (loc == null) break;
      r = await http.get(Uri.parse(loc));
    }
    final d = jsonDecode(r.body);
    if (d is Map<String, dynamic>) return d;
    return {'ok': false, 'error': 'Bad answer from mail service'};
  } catch (e) {
    return {'ok': false, 'error': 'Could not reach mail service. Check internet. ($e)'};
  }
}

/// True if this login already passed the email code in the last 12 hours.
Future<bool> otpStillValid() async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return false;
  try {
    final d = await FirebaseFirestore.instance
        .collection('otp')
        .doc(uid)
        .get(const GetOptions(source: Source.server));
    final until = d.data()?['until'];
    return until is Timestamp && until.toDate().isAfter(DateTime.now());
  } catch (_) {
    return false;
  }
}

/// Enter the 6-digit code emailed from support@sellorganise.online.
class OtpScreen extends StatefulWidget {
  const OtpScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final _code = TextEditingController();
  String? _msg;
  bool _busy = false;
  bool _error = false;

  String get _email => FirebaseAuth.instance.currentUser?.email ?? 'your email';

  @override
  void initState() {
    super.initState();
    _send(first: true);
  }

  Future<void> _send({bool first = false}) async {
    setState(() {
      _busy = true;
      _msg = 'Sending code…';
      _error = false;
    });
    final r = await mailService({'action': 'send'});
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = r['ok'] != true;
      _msg = r['ok'] == true
          ? (first
              ? 'Code sent to $_email. Check inbox and spam.'
              : 'New code sent. Check inbox and spam.')
          : '${r['error']}';
    });
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(() {
        _msg = 'Enter the 6-digit code.';
        _error = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _msg = 'Checking…';
      _error = false;
    });
    final r = await mailService({'action': 'verify', 'code': code});
    if (!mounted) return;
    if (r['ok'] == true) {
      try {
        await FirebaseAuth.instance.currentUser?.reload();
        await FirebaseAuth.instance.currentUser?.getIdToken(true);
      } catch (_) {}
      widget.onDone();
      return;
    }
    setState(() {
      _busy = false;
      _error = true;
      _msg = '${r['error']}';
    });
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
                      child: const Icon(Icons.pin_outlined,
                          color: AppColors.primaryDark, size: 28),
                    ),
                    const SizedBox(height: 18),
                    const Text('Enter login code',
                        style: TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text(
                        'We emailed a 6-digit code to $_email from support@sellorganise.online.',
                        style: const TextStyle(color: AppColors.muted)),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _code,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 10),
                      decoration: const InputDecoration(
                          counterText: '', hintText: '••••••'),
                      onChanged: (v) {
                        if (v.trim().length == 6 && !_busy) _verify();
                      },
                      onSubmitted: (_) => _verify(),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _busy ? null : _verify,
                      child: const Text('Verify'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _busy ? null : () => _send(),
                      child: const Text('Send new code'),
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
                            style: TextStyle(
                                color:
                                    _error ? Colors.red : AppColors.muted)),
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
