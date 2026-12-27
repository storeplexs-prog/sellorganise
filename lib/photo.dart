import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'ui.dart';

/// A product's small picture, or a box when it has none.
class SkuPhoto extends StatelessWidget {
  const SkuPhoto(this.data, {super.key, this.size = 40});
  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget empty() => Icon(Icons.inventory_2_outlined,
        size: size * 0.5, color: AppColors.muted);
    // A picture from a listing is kept as its web address.
    final web = data.startsWith('https://');
    Uint8List? bytes;
    try {
      if (data.isNotEmpty && !web) bytes = base64Decode(data);
    } catch (_) {}
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: Container(
        width: size,
        height: size,
        color: const Color(0xFFF1F2F6),
        child: web
            ? Image.network(data,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                errorBuilder: (_, __, ___) => empty())
            : bytes == null
            ? empty()
            : Image.memory(bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => empty()),
      ),
    );
  }
}

/// Lets the user pick a picture and shrinks it, so it takes little space in
/// the database. Null if nothing was picked.
Future<String?> pickPhoto() async {
  final file = await openFile(acceptedTypeGroups: const [
    XTypeGroup(
        label: 'Images',
        extensions: ['jpg', 'jpeg', 'png', 'webp'],
        mimeTypes: ['image/jpeg', 'image/png', 'image/webp']),
  ]);
  if (file == null) return null;
  final codec = await ui.instantiateImageCodec(await file.readAsBytes(),
      targetWidth: 128);
  final frame = await codec.getNextFrame();
  final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
  if (png == null) return null;
  return base64Encode(png.buffer.asUint8List());
}
