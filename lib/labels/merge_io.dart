import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'merge_html.dart';

/// All pages of [pdfs], in order, as one PDF.
Future<Uint8List> mergePdfs(List<Uint8List> pdfs) async {
  if (pdfs.length == 1) return pdfs.first;
  final answer = Completer<Uint8List>();
  final view = HeadlessInAppWebView(
    initialData: InAppWebViewInitialData(data: mergeHtml),
    onWebViewCreated: (c) => c.addJavaScriptHandler(
        handlerName: 'merged',
        callback: (args) {
          if (answer.isCompleted) return null;
          final m = args[0] as Map;
          if (m['pdf'] == null) {
            answer.completeError('${m['error']}');
          } else {
            answer.complete(base64Decode('${m['pdf']}'));
          }
          return null;
        }),
    onLoadStop: (c, _) => c.evaluateJavascript(
        source: 'go(${jsonEncode([for (final p in pdfs) base64Encode(p)])})'),
  );
  try {
    await view.run();
    return await answer.future.timeout(const Duration(minutes: 2));
  } finally {
    await view.dispose();
  }
}
