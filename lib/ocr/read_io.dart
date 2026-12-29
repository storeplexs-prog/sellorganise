import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';

/// Only the Android app has a reader; the PC app does not.
bool get canReadText => defaultTargetPlatform == TargetPlatform.android;

Future<String> readText(Uint8List image) async {
  final dir = await getTemporaryDirectory();
  final file = File(
      '${dir.path}/read-${DateTime.now().microsecondsSinceEpoch}.jpg');
  await file.writeAsBytes(image);
  final reader = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final got = await reader.processImage(InputImage.fromFilePath(file.path));
    // Words far apart on one row come as separate blocks ("Total" and its
    // amount): join what sits at the same height.
    final parts = [for (final b in got.blocks) ...b.lines]
      ..sort((a, b) =>
          a.boundingBox.center.dy.compareTo(b.boundingBox.center.dy));
    final rows = <List<TextLine>>[];
    for (final p in parts) {
      final last = rows.isEmpty ? null : rows.last.first.boundingBox;
      if (last != null &&
          (p.boundingBox.center.dy - last.center.dy).abs() <
              min(p.boundingBox.height, last.height) * 0.6) {
        rows.last.add(p);
      } else {
        rows.add([p]);
      }
    }
    return [
      for (final r in rows)
        (r..sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left)))
            .map((l) => l.text)
            .join(' ')
    ].join('\n');
  } finally {
    await reader.close();
    await file.delete();
  }
}
