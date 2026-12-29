// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:js' as js;
import 'dart:js_util' as js_util;
import 'dart:typed_data';

bool get canReadText => true;

Future<Object>? _worker;

/// The reader (Tesseract) sits in web/ocr of this site itself; see
/// tool/prepare.sh. It is fetched the first time it is needed.
Future<Object> _start() async {
  String at(String file) => Uri.base.resolve('ocr/$file').toString();
  if (js.context['Tesseract'] == null) {
    final script = html.ScriptElement()..src = at('tesseract.min.js');
    final ready = script.onLoad.first;
    final failed = script.onError.first.then((_) => throw 'no reader');
    html.document.head!.append(script);
    await Future.any([ready, failed]);
  }
  final folder = at('').replaceAll(RegExp(r'/$'), '');
  final made = js_util.callMethod(
      js_util.getProperty(html.window, 'Tesseract') as Object, 'createWorker', [
    'eng',
    1,
    js_util.jsify({
      'workerPath': at('worker.min.js'),
      'corePath': folder,
      'langPath': folder,
    })
  ]) as Object;
  return await js_util.promiseToFuture<Object>(made);
}

Future<String> readText(Uint8List image) async {
  final url = html.Url.createObjectUrlFromBlob(html.Blob([image]));
  try {
    final worker = await (_worker ??= _start());
    final got = await js_util
        .promiseToFuture<Object>(
            js_util.callMethod(worker, 'recognize', [url]) as Object)
        .timeout(const Duration(seconds: 60));
    final data = js_util.getProperty(got, 'data') as Object;
    return '${js_util.getProperty(data, 'text')}';
  } catch (e) {
    _worker = null;
    rethrow;
  } finally {
    html.Url.revokeObjectUrl(url);
  }
}
