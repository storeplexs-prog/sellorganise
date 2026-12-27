import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sellorganise/ims/backup.dart';

void main() {
  test('a backup opens only with its password and keeps the types', () async {
    final file = await lockBackup({
      'orders': {
        'a': {
          'at': Timestamp(5, 6),
          'data': Blob(Uint8List.fromList([1, 2])),
          'lines': [1, 'x']
        }
      }
    }, 'long password');
    final got = await openBackup(file, 'long password');
    final a = (got['orders'] as Map)['a'] as Map;
    expect(a['at'], Timestamp(5, 6));
    expect((a['data'] as Blob).bytes, [1, 2]);
    expect(a['lines'], [1, 'x']);
    expect(openBackup(file, 'other password'), throwsA(isA<String>()));
  });
}
