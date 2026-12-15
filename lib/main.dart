import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'screens/verify_email_screen.dart';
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
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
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
          if (!user.emailVerified) return const VerifyEmailScreen();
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
  late final Future<void> _ready = _refresh();

  Future<void> _refresh() async {
    try {
      await FirebaseAuth.instance.currentUser?.getIdToken(true);
    } catch (_) {
      // Offline: carry on with the cached token.
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _ready,
      builder: (context, snap) => snap.connectionState == ConnectionState.done
          ? const HomeShell()
          : const Scaffold(body: Center(child: CircularProgressIndicator())),
    );
  }
}
