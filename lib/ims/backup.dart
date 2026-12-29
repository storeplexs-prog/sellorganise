/// The encrypted backup file: every record, compressed and then locked with
/// a password (AES-256). Covered by tests.
library;

import 'dart:convert';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

/// What goes into a backup. Sign-in codes stay out.
const backupLists = [
  'accounts', 'categories', 'imsUploads', 'kitJobs', 'labels', 'listingMap',
  'masterSkus', 'members', 'orders', 'panelSync', 'pnl', 'products',
  'purchases', 'suppliers', 'putaways', 'settings', 'shelves', 'stockMoves', 'stockTemplates',
  'syncStatus', 'tasks', 'trash'
];

const _magic = 'SOBK1';

/// A record as plain JSON; times and files are marked so they come back.
Object? toPlain(Object? v) => switch (v) {
      Timestamp t => {'~time': [t.seconds, t.nanoseconds]},
      Blob b => {'~bytes': base64Encode(b.bytes)},
      Map m => {for (final e in m.entries) '${e.key}': toPlain(e.value)},
      List l => [for (final x in l) toPlain(x)],
      double d when !d.isFinite => null,
      _ => v,
    };

Object? fromPlain(Object? v) {
  if (v is List) return [for (final x in v) fromPlain(x)];
  if (v is! Map) return v;
  if (v.length == 1 && v['~time'] is List) {
    final t = v['~time'] as List;
    return Timestamp(t[0] as int, t[1] as int);
  }
  if (v.length == 1 && v['~bytes'] is String) {
    return Blob(base64Decode(v['~bytes'] as String));
  }
  return <String, dynamic>{
    for (final e in v.entries) '${e.key}': fromPlain(e.value)
  };
}

Future<SecretKey> _key(String password, List<int> salt) => Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 200000,
      bits: 256,
    ).deriveKeyFromPassword(password: password, nonce: salt);

/// [lists] is list name -> record ID -> record.
Future<Uint8List> lockBackup(
    Map<String, Map<String, Object?>> lists, String password) async {
  final plain = utf8.encode(jsonEncode(toPlain(lists)));
  final List<int>? small = GZipEncoder().encode(plain);
  final random = Random.secure();
  final salt = List<int>.generate(16, (_) => random.nextInt(256));
  final box = await AesGcm.with256bits()
      .encrypt(small!, secretKey: await _key(password, salt));
  return Uint8List.fromList(
      [...utf8.encode(_magic), ...salt, ...box.concatenation()]);
}

/// Throws with words for the person when the file or password is wrong.
Future<Map<String, dynamic>> openBackup(
    Uint8List file, String password) async {
  if (file.length < 50 || String.fromCharCodes(file.take(5)) != _magic) {
    throw 'This is not a SellOrganise backup file.';
  }
  final List<int> small;
  try {
    small = await AesGcm.with256bits().decrypt(
        SecretBox.fromConcatenation(file.sublist(21),
            nonceLength: 12, macLength: 16),
        secretKey: await _key(password, file.sublist(5, 21)));
  } on SecretBoxAuthenticationError {
    throw 'Wrong password, or the file is damaged.';
  }
  final all = jsonDecode(utf8.decode(GZipDecoder().decodeBytes(small)));
  return (fromPlain(all) as Map<String, dynamic>);
}
