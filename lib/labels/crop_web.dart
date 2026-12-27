// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';

/// Crops marketplace label PDFs with the label sorter and puts them in order.
/// Gives back one PDF of labels and one of invoices.
Future<(Uint8List, Uint8List?)> cropLabels(
    List<Uint8List> pdfs, Map<String, dynamic> masters,
    {String sort = '',
    String size = '',
    Future<void> Function(List<dynamic> rows)? keep}) async {
  final answer = Completer<(Uint8List, Uint8List?)>();
  final job = DateTime.now().microsecondsSinceEpoch;
  final frame = html.IFrameElement()
    ..style.position = 'fixed'
    ..style.left = '-10000px'
    ..style.width = '600px'
    ..style.height = '800px'
    ..src = 'labels.html?embed=1';
  final heard = html.window.onMessage.listen((e) {
    final d = e.data;
    if (d is! String || e.origin != html.window.location.origin) return;
    if (!d.startsWith('{')) return;
    final m = jsonDecode(d) as Map;
    if (m['so'] == 'labels') {
      keep?.call(m['rows'] as List);
    } else if (m['so'] == 'cropped' && m['job'] == job && !answer.isCompleted) {
      if (m['label'] == null) {
        answer.completeError('${m['error']}');
      } else {
        final invoice = '${m['invoice'] ?? ''}';
        answer.complete((
          base64Decode('${m['label']}'),
          invoice.isEmpty ? null : base64Decode(invoice)
        ));
      }
    }
  });
  final loaded = frame.onLoad.first;
  html.document.body!.append(frame);
  try {
    await loaded.timeout(const Duration(seconds: 30));
    frame.contentWindow!.postMessage(
        jsonEncode({
          'so': 'crop',
          'job': job,
          'sort': sort,
          'size': size,
          'masters': masters,
          'list': [for (final p in pdfs) base64Encode(p)],
        }),
        html.window.location.origin);
    return await answer.future.timeout(const Duration(minutes: 3));
  } finally {
    await heard.cancel();
    frame.remove();
  }
}
