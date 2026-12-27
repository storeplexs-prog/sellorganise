// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';

import 'merge_html.dart';

/// All pages of [pdfs], in order, as one PDF.
Future<Uint8List> mergePdfs(List<Uint8List> pdfs) async {
  if (pdfs.length == 1) return pdfs.first;
  final answer = Completer<Uint8List>();
  final frame = html.IFrameElement()
    ..style.display = 'none'
    ..srcdoc = mergeHtml;
  final heard = html.window.onMessage.listen((e) {
    final d = e.data;
    if (answer.isCompleted || d is! String || !d.contains('"merged"')) return;
    final m = jsonDecode(d) as Map;
    if (m['pdf'] == null) {
      answer.completeError('${m['error']}');
    } else {
      answer.complete(base64Decode('${m['pdf']}'));
    }
  });
  final loaded = frame.onLoad.first;
  html.document.body!.append(frame);
  try {
    await loaded.timeout(const Duration(seconds: 30));
    frame.contentWindow!.postMessage({
      'so': 'merge',
      'list': [for (final p in pdfs) base64Encode(p)]
    }, '*');
    return await answer.future.timeout(const Duration(minutes: 2));
  } finally {
    await heard.cancel();
    frame.remove();
  }
}
