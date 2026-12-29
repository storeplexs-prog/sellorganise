import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'data.dart';
import 'firebase_options.dart';
import 'otp.dart';

/// The owner login. Always an Admin and can never be switched off.
const String ownerEmail = 'storeplexs@gmail.com';
const List<String> roles = ['Admin', 'Staff'];

/// The parts of the app an Admin can give to a Staff member.
const List<String> appParts = [
  'Orders', 'Returns', 'Inventory', 'Products', 'Upload', 'Reports',
  'Purchases & Expenses'
];

/// Things only an Admin has until an Admin gives them to a Staff member.
/// tool/otp_apps_script.gs has the same list.
const List<String> grantParts = [
  'Channels', 'Listings', 'Cancel orders', 'Business details',
  'Backup & restore', 'Clear data'
];

/// How the parts are shown in User Management.
const Map<String, List<String>> partSections = {
  'Daily work': ['Orders', 'Returns', 'Upload', 'Purchases & Expenses'],
  'Stock and products': ['Inventory', 'Products', 'Listings'],
  'Reports': ['Reports'],
  'Company (off until given)': [
    'Channels', 'Cancel orders', 'Business details',
    'Backup & restore', 'Clear data'
  ],
};

/// Parts that show orders and buyer details. firestore.rules has the same.
const List<String> orderParts = ['Orders', 'Returns', 'Upload', 'Reports'];

/// Whether a person may use [part]. No list of parts = all of [appParts].
bool allowed(String part, {required bool admin, List<String>? parts}) {
  if (admin || part == 'Dashboard') return true;
  if (grantParts.contains(part)) return parts?.contains(part) ?? false;
  return parts == null || parts.contains(part);
}

bool canSee(String part) => me?.can(part) ?? true;

/// Whether a menu group has anything in it for this person.
bool canOpen(String group) => group == 'Channels'
    ? canSee('Channels') || canSee('Listings')
    : canSee(group);

/// Whether the signed-in person may read orders.
bool get seesOrders => orderParts.any(canSee);

/// Null when the password is strong enough, else what is missing.
String? weakPassword(String p) {
  if (p.length < 12) return 'Password needs at least 12 characters.';
  if (!RegExp('[a-z]').hasMatch(p) ||
      !RegExp('[A-Z]').hasMatch(p) ||
      !RegExp('[0-9]').hasMatch(p) ||
      !RegExp('[^A-Za-z0-9]').hasMatch(p)) {
    return 'Use a capital letter, a small letter, a number and a symbol.';
  }
  return null;
}

DocumentReference<Map<String, dynamic>> memberRef(String email) =>
    col('members').doc(email.trim().toLowerCase());

class Me {
  const Me(this.email, this.name, this.role, [this.parts]);
  final List<String>? parts;
  bool can(String part) => allowed(part, admin: isAdmin, parts: parts);
  final String email;
  final String name;
  final String role;
  bool get isAdmin => role == 'Admin' || email == ownerEmail;
  bool get isOwner => email == ownerEmail;
}

/// The signed-in team member, set after login.
Me? me;

/// Loads the signed-in user's team entry. Null = not on the team / switched off.
Future<Me?> loadMe() async {
  final u = FirebaseAuth.instance.currentUser;
  if (u == null) return null;
  final email = (u.email ?? '').toLowerCase();
  final ref = memberRef(email);
  var snap = await ref.get();
  if (!snap.exists && email == ownerEmail) {
    await ref.set({
      'email': email,
      'name': 'Admin',
      'role': 'Admin',
      'active': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
    snap = await ref.get();
  }
  final d = snap.data();
  if (d == null || d['active'] != true) return null;
  final parts = d['parts'];
  return Me(email, s(d['name']), s(d['role']),
      parts is List ? [for (final p in parts) '$p'] : null);
}

/// Creates a login for a new member without signing the admin out,
/// sends them a verification email, and adds them to the team.
Future<String> createMember({
  required String name,
  required String email,
  required String role,
  required String password,
}) async {
  final e = email.trim().toLowerCase();
  FirebaseApp app;
  try {
    app = Firebase.app('memberMaker');
  } catch (_) {
    app = await Firebase.initializeApp(
        name: 'memberMaker', options: DefaultFirebaseOptions.currentPlatform);
  }
  final auth2 = FirebaseAuth.instanceFor(app: app);
  var note = 'Login created.';
  try {
    final c = await auth2.createUserWithEmailAndPassword(
        email: e, password: password);
    await c.user?.getIdToken();
    await auth2.signOut();
  } on FirebaseAuthException catch (x) {
    if (x.code == 'email-already-in-use') {
      note = '$e already had a login. Added to the team.';
    } else {
      rethrow;
    }
  }
  await memberRef(e).set({
    'email': e,
    'name': name.trim(),
    'role': role,
    'active': true,
    'createdAt': FieldValue.serverTimestamp(),
    'addedBy': FirebaseAuth.instance.currentUser?.email,
  });
  // Welcome email with set-password link, from support@sellorganise.online.
  final r = await mailService({'action': 'invite', 'email': e, 'name': name.trim()});
  note += r['ok'] == true
      ? ' Welcome email sent to $e from support@sellorganise.online.'
      : ' Welcome email failed: ${r['error']}';
  return note;
}
