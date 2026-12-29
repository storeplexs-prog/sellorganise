import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui.dart';

/// A login lasts this many days, then email, password and code again.
const int loginDays = 7;

/// Away this long, the PIN is asked again.
const lockAfter = Duration(minutes: 5);

const pinLength = 4;
const pinTries = 5;

/// Lets a sign-out close every open page first.
final appNavigator = GlobalKey<NavigatorState>();

bool loginExpired(DateTime? signedIn, DateTime now) =>
    signedIn != null && now.difference(signedIn).inDays >= loginDays;

/// PINs too easy to guess.
String? weakPin(String pin) {
  if (RegExp(r'^(\d)\1+$').hasMatch(pin)) return 'Do not repeat one digit.';
  if ('0123456789'.contains(pin) || '9876543210'.contains(pin)) {
    return 'Do not use digits in a row.';
  }
  return null;
}

/// "salt:hash", so the PIN itself is never kept.
Future<String> sealPin(String pin, [List<int>? salt]) async {
  final r = Random.secure();
  final s = salt ?? List<int>.generate(16, (_) => r.nextInt(256));
  final key = await Pbkdf2(
          macAlgorithm: Hmac.sha256(), iterations: 20000, bits: 256)
      .deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: s);
  return '${base64Encode(s)}:${base64Encode(await key.extractBytes())}';
}

Future<bool> pinMatches(String pin, String sealed) async {
  try {
    final salt = base64Decode(sealed.split(':').first);
    return await sealPin(pin, salt) == sealed;
  } catch (_) {
    return false;
  }
}

/// Signs out if the login is older than [loginDays]. True if it did.
Future<bool> endOldLogin() async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return false;
  try {
    final t = await user.getIdTokenResult();
    if (!loginExpired(t.authTime, DateTime.now())) return false;
  } catch (_) {
    // Offline: check again later.
    return false;
  }
  await signOutEverywhere();
  return true;
}

Future<void> signOutEverywhere() async {
  appNavigator.currentState?.popUntil((r) => r.isFirst);
  await FirebaseAuth.instance.signOut();
}

/// Fingerprint / face unlock, on the Android app only.
/// Whether coming back asks for the PIN again. Only the phone app has a PIN
/// lock: a PC or web window left in the background is never locked.
bool locksOnReturn(bool phoneApp, DateTime? left, DateTime now) =>
    phoneApp && left != null && now.difference(left) >= lockAfter;

class Fingerprint {
  static bool get possible =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> available() async {
    if (!possible) return false;
    try {
      final a = LocalAuthentication();
      return await a.canCheckBiometrics &&
          (await a.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> ask() async {
    try {
      return await LocalAuthentication().authenticate(
          localizedReason: 'Unlock SellOrganise', biometricOnly: true);
    } catch (_) {
      return false;
    }
  }
}

/// What this device remembers about one person's lock.
class LockStore {
  static String _pin(String uid) => 'pin_$uid';
  static String _finger(String uid) => 'finger_$uid';
  static String _wrong(String uid) => 'pinWrong_$uid';

  static Future<String?> pin(String uid) async =>
      (await SharedPreferences.getInstance()).getString(_pin(uid));

  static Future<void> setPin(String uid, String pin) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_pin(uid), await sealPin(pin));
    await p.remove(_wrong(uid));
  }

  static Future<bool> finger(String uid) async =>
      (await SharedPreferences.getInstance()).getBool(_finger(uid)) ?? false;

  static Future<void> setFinger(String uid, bool on) async =>
      (await SharedPreferences.getInstance()).setBool(_finger(uid), on);

  static Future<int> wrong(String uid, [int? set]) async {
    final p = await SharedPreferences.getInstance();
    if (set != null) await p.setInt(_wrong(uid), set);
    return p.getInt(_wrong(uid)) ?? 0;
  }

  static Future<void> forget(String uid) async {
    final p = await SharedPreferences.getInstance();
    for (final k in [_pin(uid), _finger(uid), _wrong(uid)]) {
      await p.remove(k);
    }
  }
}

enum _Stage { open, checking, locked, setUp }

/// Sits above every page and covers the app until the PIN is given.
class AppLock extends StatefulWidget {
  const AppLock({super.key, required this.child});
  final Widget child;

  static final _inside = ValueNotifier<String?>(null);
  static final _change = ValueNotifier<int>(0);

  /// Asks for a new PIN now.
  static void changePin() => _change.value++;

  @override
  State<AppLock> createState() => _AppLockState();
}

/// Put around the app's home once the person is fully signed in.
class Opened extends StatefulWidget {
  const Opened({super.key, required this.uid, required this.child});
  final String uid;
  final Widget child;

  @override
  State<Opened> createState() => _OpenedState();
}

class _OpenedState extends State<Opened> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppLock._inside.value = widget.uid;
    });
  }

  @override
  void dispose() {
    final uid = widget.uid;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (AppLock._inside.value == uid) AppLock._inside.value = null;
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _AppLockState extends State<AppLock> with WidgetsBindingObserver {
  _Stage _stage = _Stage.open;
  DateTime? _left;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLock._inside.addListener(_entered);
    AppLock._change.addListener(_newPin);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppLock._inside.removeListener(_entered);
    AppLock._change.removeListener(_newPin);
    super.dispose();
  }

  void _show(_Stage stage) {
    if (mounted) setState(() => _stage = stage);
  }

  void _newPin() => _show(_Stage.setUp);

  Future<void> _entered() async {
    final uid = AppLock._inside.value;
    // The PIN lock belongs to the phone app; PC and web have none.
    if (!Fingerprint.possible || uid == null) return _show(_Stage.open);
    _show(_Stage.checking);
    try {
      if (await LockStore.pin(uid) == null) return _show(_Stage.setUp);
      // Just typed the password and code: no PIN on top.
      final t =
          await FirebaseAuth.instance.currentUser?.getIdTokenResult();
      final at = t?.authTime;
      final fresh = at != null &&
          DateTime.now().difference(at) < const Duration(minutes: 3);
      _show(fresh ? _Stage.open : _Stage.locked);
    } catch (e) {
      // The device cannot keep a PIN (private window): do not shut them out.
      debugPrint('Lock: $e');
      _show(_Stage.open);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _left ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _left;
      _left = null;
      endOldLogin();
      if (_stage == _Stage.open &&
          AppLock._inside.value != null &&
          locksOnReturn(Fingerprint.possible, left, DateTime.now())) {
        _show(_Stage.locked);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = AppLock._inside.value;
    final covered = uid != null && _stage != _Stage.open;
    return Stack(children: [
      ExcludeFocus(excluding: covered, child: widget.child),
      if (covered)
        Positioned.fill(
          child: switch (_stage) {
            _Stage.locked => PinScreen(
                key: const ValueKey('locked'),
                uid: uid,
                setUp: false,
                onDone: () => _show(_Stage.open)),
            _Stage.setUp => PinScreen(
                key: const ValueKey('setUp'),
                uid: uid,
                setUp: true,
                onDone: () => _show(_Stage.open)),
            _ => const ColoredBox(color: Color(0xFF1A1B3A)),
          },
        ),
    ]);
  }
}

/// Number pad: unlocking, or choosing the PIN (typed twice).
class PinScreen extends StatefulWidget {
  const PinScreen(
      {super.key,
      required this.uid,
      required this.setUp,
      required this.onDone});
  final String uid;
  final bool setUp;
  final VoidCallback onDone;

  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen> {
  var _typed = '';
  String? _first;
  String? _error;
  var _busy = false;
  var _finger = false; // available (setting up) or switched on (unlocking)
  var _useFinger = true;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    var finger = await Fingerprint.available();
    if (!widget.setUp) finger = finger && await LockStore.finger(widget.uid);
    if (!mounted) return;
    setState(() => _finger = finger);
    if (finger && !widget.setUp) _touch();
  }

  Future<void> _touch() async {
    if (await Fingerprint.ask() && mounted) {
      await LockStore.wrong(widget.uid, 0);
      widget.onDone();
    }
  }

  void _key(String d) {
    if (_busy || _typed.length >= pinLength) return;
    setState(() {
      _typed += d;
      _error = null;
    });
    if (_typed.length == pinLength) _full();
  }

  void _back() {
    if (_busy || _typed.isEmpty) return;
    setState(() => _typed = _typed.substring(0, _typed.length - 1));
  }

  Future<void> _full() async {
    setState(() => _busy = true);
    final pin = _typed;
    String? error;
    var done = false;
    if (!widget.setUp) {
      final sealed = await LockStore.pin(widget.uid);
      if (sealed != null && await pinMatches(pin, sealed)) {
        await LockStore.wrong(widget.uid, 0);
        done = true;
      } else {
        final n = await LockStore.wrong(
            widget.uid, await LockStore.wrong(widget.uid) + 1);
        if (n >= pinTries) {
          await _signOut();
          return;
        }
        error = 'Wrong PIN. ${pinTries - n} tries left.';
      }
    } else if (_first == null) {
      error = weakPin(pin);
      if (error == null) _first = pin;
    } else if (_first == pin) {
      await LockStore.setPin(widget.uid, pin);
      final finger = _finger && _useFinger && await Fingerprint.ask();
      await LockStore.setFinger(widget.uid, finger);
      done = true;
    } else {
      _first = null;
      error = 'The two PINs did not match. Start again.';
    }
    if (!mounted) return;
    if (done) {
      widget.onDone();
      return;
    }
    if (error != null) HapticFeedback.mediumImpact();
    setState(() {
      _typed = '';
      _error = error;
      _busy = false;
    });
  }

  Future<void> _signOut() async {
    await LockStore.forget(widget.uid);
    await signOutEverywhere();
  }

  KeyEventResult _keyboard(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final c = e.character;
    if (c != null && RegExp(r'^\d$').hasMatch(c)) {
      _key(c);
    } else if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _pad(Widget child, VoidCallback? onTap) => Padding(
        padding: const EdgeInsets.all(7),
        child: SizedBox.square(
          dimension: 68,
          child: Material(
            color: Colors.white.withAlpha(onTap == null ? 0 : 20),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Center(child: child),
            ),
          ),
        ),
      );

  Widget _digit(String d) => _pad(
      Text(d,
          style: const TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w600)),
      () => _key(d));

  @override
  Widget build(BuildContext context) {
    final title = !widget.setUp
        ? 'Enter your PIN'
        : _first == null
            ? 'Set a $pinLength-digit PIN'
            : 'Type the PIN again';
    return Focus(
      autofocus: true,
      onKeyEvent: _keyboard,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: AppColors.night),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const LogoMark(size: 56),
                  const SizedBox(height: 18),
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(height: 18),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < pinLength; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _typed.length
                              ? AppColors.accent
                              : Colors.transparent,
                          border:
                              Border.all(color: AppColors.accent, width: 2),
                        ),
                      ),
                  ]),
                  SizedBox(
                    height: 40,
                    child: Center(
                      child: Text(_error ?? '',
                          style: const TextStyle(color: Color(0xFFFFB4A8))),
                    ),
                  ),
                  for (final row in const [
                    ['1', '2', '3'],
                    ['4', '5', '6'],
                    ['7', '8', '9']
                  ])
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      for (final d in row) _digit(d)
                    ]),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    !widget.setUp && _finger
                        ? _pad(
                            const Icon(Icons.fingerprint,
                                color: AppColors.accent, size: 34),
                            _touch)
                        : _pad(const SizedBox(), null),
                    _digit('0'),
                    _pad(
                        const Icon(Icons.backspace_outlined,
                            color: Colors.white),
                        _back),
                  ]),
                  const SizedBox(height: 10),
                  if (widget.setUp && _finger)
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => _useFinger = !_useFinger),
                      icon: Icon(
                          _useFinger
                              ? Icons.check_box
                              : Icons.check_box_outline_blank,
                          color: AppColors.accent),
                      label: const Text('Also unlock with fingerprint',
                          style: TextStyle(color: Colors.white)),
                    ),
                  TextButton(
                    onPressed: _signOut,
                    child: Text(widget.setUp ? 'Sign out' : 'Forgot PIN? Sign in again',
                        style: const TextStyle(color: AppColors.accent)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
