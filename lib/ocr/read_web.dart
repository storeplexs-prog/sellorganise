// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

bool get canReadText => true;

Future<JSObject>? _worker;

/// The reader (Tesseract) sits in web/ocr of this site itself; see
/// tool/prepare.sh. It is fetched the first time it is needed.
Future<JSObject> _start() async {
  String at(String file) => Uri.base.resolve('ocr/$file').toString();
  if (globalContext['Tesseract'] == null) {
    final script = html.ScriptElement()..src = at('tesseract.min.js');
    final ready = script.onLoad.first;
    final failed = script.onError.first.then((_) => throw 'no reader');
    html.document.head!.append(script);
    await Future.any([ready, failed]);
  }
  final folder = at('').replaceAll(RegExp(r'/$'), '');
  final made = (globalContext['Tesseract'] as JSObject)
      .callMethod<JSPromise<JSObject>>(
          'createWorker'.toJS,
          'eng'.toJS,
          1.toJS,
          {
            'workerPath': at('worker.min.js'),
            'corePath': folder,
            'langPath': folder,
          }.jsify());
  return made.toDart;
}

Future<String> readText(Uint8List image) async {
  final url = html.Url.createObjectUrlFromBlob(html.Blob([image]));
  try {
    final worker = await (_worker ??= _start());
    final got = await worker
        .callMethod<JSPromise<JSObject>>('recognize'.toJS, url.toJS)
        .toDart
        .timeout(const Duration(seconds: 60));
    final data = got['data'] as JSObject;
    return (data['text'] as JSString).toDart;
  } catch (e) {
    _worker = null;
    rethrow;
  } finally {
    html.Url.revokeObjectUrl(url);
  }
}
