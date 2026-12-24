import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'data.dart';
import 'firebase_options.dart';
import 'otp.dart';

/// The owner login. Always an Admin and can never be switched off.
const String ownerEmail = 'storeplexs@gmail.com';
const List<String> roles = ['Admin', 'Staff'];

DocumentReference<Map<String, dynamic>> memberRef(String email) =>
    col('members').doc(email.trim().toLowerCase());

class Me {
  const Me(this.email, this.name, this.role);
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
      'name': 'Owner',
      'role': 'Admin',
      'active': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
    snap = await ref.get();
  }
  final d = snap.data();
  if (d == null || d['active'] != true) return null;
  return Me(email, s(d['name']), s(d['role']));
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
