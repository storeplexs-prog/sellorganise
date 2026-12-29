import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'app_lock.dart';
import 'firebase_options.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'screens/mobile/mobile_shell.dart';
import 'otp.dart';
import 'phone_view.dart';
import 'password_age.dart';
import 'team.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const SellOrganiseApp());
}

class SellOrganiseApp extends StatelessWidget {
  const SellOrganiseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SellOrganise',
      navigatorKey: appNavigator,
      builder: (context, child) => phoneView
          ? PhoneFrame(child: AppLock(child: child!))
          : AppLock(child: child!),
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      // On the PC, lists can also be dragged with the mouse or touchpad.
      scrollBehavior: const MaterialScrollBehavior()
          .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
      home: StreamBuilder<User?>(
        // userChanges also fires after reload(), so a verified email opens the app.
        stream: FirebaseAuth.instance.userChanges(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Scaffold(
                body: Center(child: CircularProgressIndicator()));
          }
          final user = snap.data;
          if (user == null) return const LoginScreen();
          return _FreshToken(key: ValueKey(user.uid));
        },
      ),
    );
  }
}

/// Refreshes the login token once, so the database sees the verified email,
/// then opens the app.
class _FreshToken extends StatefulWidget {
  const _FreshToken({super.key});

  @override
  State<_FreshToken> createState() => _FreshTokenState();
}

class _FreshTokenState extends State<_FreshToken> {
  late Future<void> _ready = _refresh();

  String? _error;
  bool _needCode = false;
  bool _oldPassword = false;

  Future<void> _refresh() async {
    if (await endOldLogin()) return;
    // Every login needs the emailed code (valid 7 days, like the login).
    _needCode = !await otpStillValid();
    if (_needCode) return;
    try {
      await FirebaseAuth.instance.currentUser?.getIdToken(true);
    } catch (_) {
      // Offline: carry on with the cached token.
    }
    try {
      me = await loadMe();
      _oldPassword = me != null && await passwordExpired();
    } catch (e) {
      me = null;
      _error = '$e';
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _ready,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (_needCode) {
          return OtpScreen(
              onDone: () => setState(() => _ready = _refresh()));
        }
        if (me == null) return _NoAccess(error: _error);
        if (_oldPassword) {
          return NewPasswordScreen(
              onDone: () => setState(() => _ready = _refresh()));
        }
        // Phones (the Android app, or a phone's browser) get the phone app.
        return Opened(
          uid: FirebaseAuth.instance.currentUser?.uid ?? '',
          child: phoneView ||
                  defaultTargetPlatform == TargetPlatform.android ||
                  defaultTargetPlatform == TargetPlatform.iOS
              ? const MobileShell()
              : const HomeShell(),
        );
      },
    );
  }
}

/// Signed in, but not on the team (or switched off).
class _NoAccess extends StatelessWidget {
  const _NoAccess({this.error});
  final String? error;

  @override
  Widget build(BuildContext context) {
    final email = FirebaseAuth.instance.currentUser?.email ?? '';
    return Scaffold(
      body: Center(
        child: Padding(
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
                    const Icon(Icons.lock_person_outlined,
                        size: 44, color: AppColors.amber),
                    const SizedBox(height: 14),
                    const Text('No access yet',
                        style: TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text(
                        '$email is not on the team, or was switched off. Ask an admin to add you in Team & logins.',
                        style: const TextStyle(color: AppColors.muted)),
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(error!,
                          style: const TextStyle(
                              fontSize: 11, color: AppColors.muted)),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () => FirebaseAuth.instance.signOut(),
                      child: const Text('Sign out'),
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
