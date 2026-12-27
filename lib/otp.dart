import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'ui.dart';

/// Mail service (Google Apps Script running as sellorganise@gmail.com).
/// Sends login codes, welcome links and password-reset links.
const mailServiceUrl =
    'https://script.google.com/macros/s/AKfycby9JsKbf-Nmtc3QyAOhu8rddNAMwbgUV-jWKF9ruu4uIU2DhYNor-WZDvn0D0_PLPnX/exec';

/// Marketplace actions (api_*) run on Cloud Functions; codes and emails stay
/// on the mail service above.
const marketServiceUrl =
    'https://asia-south1-sellorganise-6878f.cloudfunctions.net/api';

String serviceUrlFor(Object? action) =>
    '$action'.startsWith('api_') ? marketServiceUrl : mailServiceUrl;

/// Calls the mail service. Returns {ok: bool, error?: String}.
Future<Map<String, dynamic>> mailService(Map<String, dynamic> body,
    {bool withToken = true}) async {
  try {
    if (withToken) {
      body['idToken'] = await FirebaseAuth.instance.currentUser?.getIdToken();
    }
    var r = await http.post(Uri.parse(serviceUrlFor(body['action'])),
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
  bool _done = false;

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
      if (!mounted) return;
      // Show the green tick for a moment before the app opens.
      setState(() => _done = true);
      await Future<void>.delayed(const Duration(milliseconds: 700));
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
                    Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
                        transitionBuilder: (child, a) =>
                            ScaleTransition(scale: a, child: child),
                        child: _done
                            ? const Icon(Icons.check_circle,
                                key: ValueKey('ok'),
                                size: 56,
                                color: AppColors.green)
                            : const LogoMark(key: ValueKey('logo'), size: 56),
                      ),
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
                    _CodeBoxes(
                      controller: _code,
                      onChanged: (v) {
                        setState(() {});
                        if (v.length == 6 && !_busy) _verify();
                      },
                      onDone: _verify,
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

/// Six boxes for the code. One hidden field holds the typing, so paste and
/// backspace work as usual.
class _CodeBoxes extends StatelessWidget {
  const _CodeBoxes(
      {required this.controller,
      required this.onChanged,
      required this.onDone});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final code = controller.text;
    return SizedBox(
      height: 56,
      child: Stack(children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (var i = 0; i < 6; i++)
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i < code.length ? AppColors.mint : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: i == code.length
                          ? AppColors.primary
                          : AppColors.border,
                      width: i == code.length ? 2 : 1),
                ),
                child: Text(i < code.length ? code[i] : '',
                    style: const TextStyle(
                        fontSize: 24, fontWeight: FontWeight.w800)),
              ),
            ),
        ]),
        Positioned.fill(
          child: TextField(
            controller: controller,
            autofocus: true,
            showCursor: false,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            style: const TextStyle(color: Colors.transparent),
            decoration: const InputDecoration(
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none),
            onChanged: onChanged,
            onSubmitted: (_) => onDone(),
          ),
        ),
      ]),
    );
  }
}
