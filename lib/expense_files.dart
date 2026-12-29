/// Bills and payment screenshots of Purchases & Expenses: choosing, shrinking,
/// uploading and showing. Files are read only through the signed-in app
/// (storage.rules); no public link is ever saved.
library;

import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'expense_logic.dart';
import 'ims/files.dart';
import 'ui.dart';
import 'widgets.dart';

/// A chosen file that is not uploaded yet.
class NewFile {
  NewFile(this.name, this.bytes, this.type);
  final String name, type;
  final Uint8List bytes;
}

final _phone = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Checks and shrinks one file. Throws a sentence for the person.
Future<NewFile> prepareFile(String name, Uint8List bytes) async {
  var type = fileType(bytes);
  if (type == null) throw '$name: only JPG, PNG and PDF can be added.';
  if (type != 'application/pdf') {
    final small = await _shrink(bytes);
    // A small, clean screenshot can be lighter as it is.
    if (small != null && small.length < bytes.length) {
      bytes = small;
      type = 'image/jpeg';
      name = '${name.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '')}.jpg';
    }
  }
  if (bytes.length > maxFileBytes) throw '$name is bigger than 5 MB.';
  return NewFile(name, bytes, type);
}

/// The photo as a JPEG no longer than [photoSide] on either side.
Future<Uint8List?> _shrink(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final about = await ui.ImageDescriptor.encoded(buffer);
    final wide = about.width >= about.height;
    final big = (wide ? about.width : about.height) > photoSide;
    final codec = await about.instantiateCodec(
        targetWidth: big && wide ? photoSide : null,
        targetHeight: big && !wide ? photoSide : null);
    final frame = (await codec.getNextFrame()).image;
    final raw = await frame.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (raw == null) return null;
    final picture = img.Image.fromBytes(
        width: frame.width,
        height: frame.height,
        bytes: raw.buffer,
        numChannels: 4);
    return img.encodeJpg(picture, quality: 75);
  } catch (e) {
    debugPrint('Shrink: $e');
    return null;
  }
}

/// Uploads one file and returns what the entry remembers about it.
Future<Map<String, dynamic>> uploadFile(
    String owner, String entry, NewFile f) async {
  final store = FirebaseStorage.instance
    ..setMaxUploadRetryTime(const Duration(seconds: 30));
  final path = filePath(
      owner, entry, '${DateTime.now().microsecondsSinceEpoch}', f.name);
  final task = store
      .ref(path)
      .putData(f.bytes, SettableMetadata(contentType: f.type));
  try {
    await task.timeout(const Duration(seconds: 60));
  } catch (e) {
    task.cancel().ignore();
    rethrow;
  }
  return {'name': f.name, 'path': path, 'type': f.type, 'size': f.bytes.length};
}

String _size(Object? bytes) {
  final b = bytes is num ? bytes : 0;
  return b >= 1024 * 1024
      ? '${(b / 1024 / 1024).toStringAsFixed(1)} MB'
      : '${(b / 1024).ceil()} KB';
}

/// One photo from the phone's camera, checked and shrunk. Null if none.
Future<NewFile?> takePhoto(BuildContext context) async {
  if (!_phone) return null;
  try {
    final f = await ImagePicker().pickImage(source: ImageSource.camera);
    if (f == null) return null;
    return await prepareFile(f.name, await f.readAsBytes());
  } catch (e) {
    if (context.mounted) toast(context, 'Camera did not open: $e');
    return null;
  }
}

/// The files of one bill or one payment: saved ones, chosen ones and buttons
/// to add more (several at once). On PC and web files can be dropped on it.
class FileBox extends StatelessWidget {
  const FileBox(
      {super.key,
      required this.title,
      required this.saved,
      required this.picked,
      required this.onChanged,
      this.onRemoveSaved});
  final String title;
  final List<Map<String, dynamic>> saved;
  final List<NewFile> picked;
  final VoidCallback onChanged;
  final void Function(Map<String, dynamic> file)? onRemoveSaved;

  Future<void> _add(BuildContext context, List<XFile> files) async {
    for (final f in files) {
      try {
        picked.add(await prepareFile(f.name, await f.readAsBytes()));
        onChanged();
      } catch (e) {
        if (context.mounted) toast(context, '$e');
      }
    }
  }

  Future<void> _choose(BuildContext context) async => _add(
      context,
      await openFiles(acceptedTypeGroups: const [
        XTypeGroup(
            label: 'Bill or screenshot',
            extensions: ['jpg', 'jpeg', 'png', 'pdf'],
            mimeTypes: ['image/jpeg', 'image/png', 'application/pdf']),
      ]));

  Future<void> _camera(BuildContext context) async {
    final got = await takePhoto(context);
    if (got == null) return;
    picked.add(got);
    onChanged();
  }

  Future<void> _gallery(BuildContext context) async {
    final got = await ImagePicker().pickMultiImage();
    if (context.mounted) await _add(context, got);
  }

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          border: Border.all(color: AppColors.muted.withValues(alpha: 0.3)),
          borderRadius: BorderRadius.circular(10)),
      child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            for (final f in saved)
              InputChip(
                  avatar: const Icon(Icons.cloud_done_outlined, size: 16),
                  label: Text('${f['name']} (${_size(f['size'])})'),
                  onPressed: () => showSaved(context, f),
                  onDeleted: onRemoveSaved == null
                      ? null
                      : () => onRemoveSaved!(f)),
            for (final f in picked)
              InputChip(
                  avatar: f.type == 'application/pdf'
                      ? const Icon(Icons.picture_as_pdf_outlined, size: 16)
                      : CircleAvatar(backgroundImage: MemoryImage(f.bytes)),
                  label: Text(
                      '${f.name} (${_size(f.bytes.length)}, not uploaded)'),
                  onPressed: f.type == 'application/pdf'
                      ? null
                      : () => _show(context, f.name, f.bytes, f.type),
                  onDeleted: () {
                    picked.remove(f);
                    onChanged();
                  }),
            if (_phone) ...[
              TextButton.icon(
                  onPressed: () => _camera(context),
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: const Text('Camera')),
              TextButton.icon(
                  onPressed: () => _gallery(context),
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Gallery')),
            ],
            TextButton.icon(
                onPressed: () => _choose(context),
                icon: const Icon(Icons.attach_file, size: 18),
                label: Text(_phone
                    ? 'PDF / File'
                    : MediaQuery.sizeOf(context).width < 600
                        ? 'Add photo or PDF'
                        : 'Choose or drop files')),
          ]),
    );
    if (_phone) return box;
    return DropTarget(
        onDragDone: (d) {
          if (context.mounted) _add(context, d.files);
        },
        child: box);
  }
}

/// Opens a saved file: preview with zoom, and download.
Future<void> showSaved(BuildContext context, Map<String, dynamic> f) async {
  try {
    final bytes = await FirebaseStorage.instance
        .ref('${f['path']}')
        .getData(maxFileBytes);
    if (bytes == null) throw 'empty file';
    if (context.mounted) {
      await _show(context, '${f['name']}', bytes, '${f['type']}');
    }
  } catch (e) {
    if (context.mounted) toast(context, 'Could not open the file: $e');
  }
}

Future<void> _show(
        BuildContext context, String name, Uint8List bytes, String type) =>
    showDialog(
        context: context,
        builder: (c) => Dialog(
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 900, maxHeight: 750),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      Expanded(
                          child: Text(name, overflow: TextOverflow.ellipsis)),
                      TextButton.icon(
                          onPressed: () => giveFile(context, name, bytes),
                          icon: const Icon(Icons.download, size: 18),
                          label: const Text('Download')),
                      IconButton(
                          onPressed: () => Navigator.pop(c),
                          icon: const Icon(Icons.close)),
                    ]),
                  ),
                  Flexible(
                      child: type == 'application/pdf'
                          ? const Padding(
                              padding: EdgeInsets.all(30),
                              child: Text('Press Download to read this PDF.'))
                          : InteractiveViewer(
                              maxScale: 6, child: Image.memory(bytes))),
                ]),
              ),
            ));
