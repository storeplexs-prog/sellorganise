import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../otp.dart';
import '../ui.dart';

/// Sign-in problems in plain words.
String loginError(String code, String? message) {
  final all = '$code ${message ?? ''}'.toLowerCase();
  // Firebase on the web sometimes reports a refused password only as
  // "internal error".
  if (const [
    'wrong-password', 'invalid-credential', 'invalid-login', 'invalid_login',
    'invalid_password', 'user-not-found'
  ].any(all.contains)) {
    return 'Wrong email or password.';
  }
  if (all.contains('internal')) {
    return 'Sign in failed. Check your email and password and try again.';
  }
  if (all.contains('too-many-requests')) {
    return 'Too many tries. Wait a few minutes, then try again.';
  }
  if (all.contains('network')) return 'No internet connection.';
  return message ?? code;
}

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
      setState(() => _msg = loginError(e.code, e.message));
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
        const Text('Log in to see today\'s parcels.',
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
                          ? 'If this email has a login, a reset link was sent from support@sellorganise.online.'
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
        const Text('No login yet? Ask your company admin to add you.',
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
          child: Appear(order: 2, child: _form()),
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
                    LogoWord(height: 24),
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
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _LivingPanel(
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    LogoMark(size: 40),
                    SizedBox(width: 12),
                    LogoWord(height: 26, white: true),
                  ]),
                  Expanded(child: _Channels()),
                  Text('Every order from\nevery panel, in one place',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          height: 1.2,
                          fontWeight: FontWeight.w700)),
                  SizedBox(height: 12),
                  Text(
                      'Pack, ship, take returns and keep stock right for Amazon, Flipkart, Meesho, Etsy and Shopify.',
                      style: TextStyle(color: Color(0xFFC9CAE8), fontSize: 15)),
                ],
              ),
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

/// The marketplaces, with light running from each into our box.
class _Channels extends StatefulWidget {
  const _Channels();

  @override
  State<_Channels> createState() => _ChannelsState();
}

class _ChannelsState extends State<_Channels>
    with SingleTickerProviderStateMixin {
  late final _run =
      AnimationController(vsync: this, duration: const Duration(seconds: 3));

  static const _names = [
    ('Amazon', Color(0xFFF59E0B)),
    ('Flipkart', Color(0xFF5B8CFF)),
    ('Meesho', Color(0xFFF062A6)),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _run.stop();
    } else if (!_run.isAnimating) {
      _run.repeat();
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final w = box.maxWidth, h = box.maxHeight;
        // A short window has no room for the picture.
        if (h < 150) return const SizedBox();
        final gap = (h / 3).clamp(50.0, 96.0);
        final ys = [for (var i = -1; i <= 1; i++) h / 2 + i * gap];
        final end = Offset(w - 118, h / 2);
        return Stack(children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _run,
              builder: (_, __) => CustomPaint(
                  painter: _Lines(
                      [for (final y in ys) Offset(124, y)], end, _run.value)),
            ),
          ),
          for (var i = 0; i < 3; i++)
            Positioned(
              left: 0,
              top: ys[i] - 20,
              width: 124,
              height: 40,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: const Color(0x14FFFFFF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0x2EFFFFFF)),
                ),
                child: Row(children: [
                  Icon(Icons.circle, size: 10, color: _names[i].$2),
                  const SizedBox(width: 9),
                  Text(_names[i].$1,
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          Positioned(
              left: end.dx, top: end.dy - 52, child: const LogoMark(size: 104)),
        ]);
      });
}

class _Lines extends CustomPainter {
  _Lines(this.from, this.to, this.t);
  final List<Offset> from;
  final Offset to;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < from.length; i++) {
      final a = from[i];
      final mid = (a.dx + to.dx) / 2;
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..cubicTo(mid, a.dy, mid, to.dy, to.dx, to.dy);
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = const Color(0x40A5A0FF));
      for (final m in path.computeMetrics()) {
        final at = m.length * ((t + i / 3) % 1);
        canvas.drawPath(
            m.extractPath(at - 34, at),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5
              ..strokeCap = StrokeCap.round
              ..color = AppColors.accent);
      }
    }
  }

  @override
  bool shouldRepaint(_Lines old) => old.t != t || old.to != to;
}

/// Dark panel with soft lights that drift slowly behind the text.
class _LivingPanel extends StatefulWidget {
  const _LivingPanel({required this.child});
  final Widget child;

  @override
  State<_LivingPanel> createState() => _LivingPanelState();
}

class _LivingPanelState extends State<_LivingPanel>
    with SingleTickerProviderStateMixin {
  late final _move =
      AnimationController(vsync: this, duration: const Duration(seconds: 12));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _move.stop();
    } else if (!_move.isAnimating) {
      _move.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  Widget _light(Alignment from, Alignment to, double size, Color c) => Align(
        alignment: Alignment.lerp(
            from, to, Curves.easeInOut.transform(_move.value))!,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [c, c.withValues(alpha: 0)])),
        ),
      );

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: AppColors.night),
          child: Stack(fit: StackFit.expand, children: [
            AnimatedBuilder(
              animation: _move,
              builder: (_, __) => Stack(children: [
                _light(const Alignment(-1.4, -1), const Alignment(0.6, -0.2),
                    460, const Color(0x554F46D8)),
                _light(const Alignment(1.4, 1), const Alignment(-0.4, 0.3),
                    520, const Color(0x44A5A0FF)),
                _light(const Alignment(1, -1.2), const Alignment(0, 1.2), 300,
                    const Color(0x224338CA)),
              ]),
            ),
            Padding(padding: const EdgeInsets.all(44), child: widget.child),
          ]),
        ),
      );
}
