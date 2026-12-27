import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Crops marketplace label PDFs with the label sorter and puts them in order.
/// Gives back one PDF of labels and one of invoices.
Future<(Uint8List, Uint8List?)> cropLabels(
    List<Uint8List> pdfs, Map<String, dynamic> masters,
    {String sort = '',
    String size = '',
    Future<void> Function(List<dynamic> rows)? keep}) async {
  final answer = Completer<(Uint8List, Uint8List?)>();
  final job = jsonEncode({
    'job': 1,
    'sort': sort,
    'size': size,
    'list': [for (final p in pdfs) base64Encode(p)],
  });
  final view = HeadlessInAppWebView(
    initialUrlRequest: URLRequest(
        url: WebUri('https://app.sellorganise.online/labels.html?embed=1')),
    onWebViewCreated: (c) {
      c.addJavaScriptHandler(
          handlerName: 'labels',
          callback: (args) async {
            await keep?.call(args[0] as List);
            return null;
          });
      c.addJavaScriptHandler(
          handlerName: 'cropped',
          callback: (args) {
            if (answer.isCompleted) return null;
            final m = args[0] as Map;
            if (m['label'] == null) {
              answer.completeError('${m['error']}');
            } else {
              final invoice = '${m['invoice'] ?? ''}';
              answer.complete((
                base64Decode('${m['label']}'),
                invoice.isEmpty ? null : base64Decode(invoice)
              ));
            }
            return null;
          });
    },
    onLoadStop: (c, _) => c.evaluateJavascript(
        source:
            'window.soMasters(${jsonEncode(masters)}); window.soCrop($job)'),
  );
  try {
    await view.run();
    return await answer.future.timeout(const Duration(minutes: 3));
  } finally {
    await view.dispose();
  }
}
