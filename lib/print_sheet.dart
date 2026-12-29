import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:printing/printing.dart';

import 'labels/save.dart';
import 'ui.dart' show AppColors;
import 'usb_print.dart';
import 'widgets.dart';

/// Asks what to do with a saved PDF. Nothing is printed until a button is
/// pressed, and the sheet stays open for the next choice.
Future<void> showPrintSheet(BuildContext context, String name, String path,
    Uint8List bytes) async {
  var printer = await usbPrinterName();
  while (context.mounted) {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => _PrintSheet(path: path, printer: printer),
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case 'usb':
        await usbPrint(context, bytes);
      case 'phone':
        await Printing.layoutPdf(name: name, onLayout: (_) async => bytes);
      case 'open':
        await OpenFilex.open(path);
      case 'zip':
        try {
          final zip = Archive()
            ..addFile(ArchiveFile(name, bytes.length, bytes));
          final saved = await saveLabelFile(
              name.replaceAll('.pdf', '.zip'),
              Uint8List.fromList(ZipEncoder().encode(zip)),
              open: false);
          if (context.mounted && saved != null) toast(context, 'Saved: $saved');
        } catch (e) {
          if (context.mounted) toast(context, 'ZIP not made: $e');
        }
      case 'settings':
        await Navigator.push(context,
            MaterialPageRoute(builder: (_) => const UsbPrinterPage()));
    }
    printer = await usbPrinterName();
  }
}

class _PrintSheet extends StatelessWidget {
  const _PrintSheet({required this.path, required this.printer});

  final String path;
  final String? printer;

  Widget _tile(BuildContext context, IconData icon, String label, String value) =>
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14))),
            onPressed: () => Navigator.pop(context, value),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 24, color: AppColors.primary),
              const SizedBox(height: 6),
              Text(label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final on = printer != null;
    final colour = on ? Colors.green : Colors.orange;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Your file is ready',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(path,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: colour.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Icon(Icons.circle, size: 11, color: colour),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                        on ? '$printer is connected' : 'No USB printer connected',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                      tooltip: 'Printer settings',
                      onPressed: () => Navigator.pop(context, 'settings'),
                      icon: const Icon(Icons.tune_rounded)),
                ]),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14))),
                  onPressed: () => Navigator.pop(context, 'usb'),
                  icon: const Icon(Icons.print_rounded),
                  label: const Text('Print on USB printer')),
              const SizedBox(height: 10),
              Row(children: [
                _tile(context, Icons.picture_as_pdf_rounded, 'Open PDF', 'open'),
                _tile(context, Icons.folder_zip_rounded, 'Save ZIP', 'zip'),
                _tile(context, Icons.wifi_rounded, 'Other printer', 'phone'),
              ]),
              const SizedBox(height: 6),
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done')),
            ]),
      ),
    );
  }
}
