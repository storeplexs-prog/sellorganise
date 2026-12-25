import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../labels/embed.dart';
import '../labels/save.dart';
import '../ui.dart';
import '../widgets.dart';
import '../import_orders.dart';
import '../label_store.dart';

/// Meesho label sorter: sorts label PDFs by courier and SKU, crops to
/// 3x5 / 4x6 or keeps A4, and saves one PDF per courier + SKU (or a ZIP).
/// The PDFs are read on this device; nothing is uploaded.
const labelSorterUrl =
    'https://app.sellorganise.online/labels.html?embed=1';

class LabelsScreen extends StatelessWidget {
  const LabelsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const _WebLabels();
    return const _AppLabels();
  }
}

/// Website version: sorter shown inside the page.
class _WebLabels extends StatelessWidget {
  const _WebLabels();

  @override
  Widget build(BuildContext context) => labelSorterFrame(labelSorterUrl);
}

/// PC / Android app: sorter inside the app, files saved to Downloads.
class _AppLabels extends StatefulWidget {
  const _AppLabels();

  @override
  State<_AppLabels> createState() => _AppLabelsState();
}

class _AppLabelsState extends State<_AppLabels>
    with AutomaticKeepAliveClientMixin {
  double _progress = 0;
  bool _failed = false;
  InAppWebViewController? _web;

  /// Label PDFs downloaded from a panel and not yet put in the sorter.
  List<String> _new = const [];
  final _done = <String>{};
  final _since = DateTime.now().subtract(const Duration(hours: 12));
  Timer? _watch;

  @override
  void initState() {
    super.initState();
    _look();
    _watch = Timer.periodic(const Duration(seconds: 5), (_) => _look());
  }

  @override
  void dispose() {
    _watch?.cancel();
    super.dispose();
  }

  Future<void> _look() async {
    final found = [
      for (final p in await newLabelPdfs(_since))
        if (!_done.contains(p)) p
    ];
    if (mounted && !listEquals(found, _new)) setState(() => _new = found);
  }

  String _nameOf(String path) => path.split(RegExp(r'[\\/]')).last;

  Future<void> _addNew() async {
    final web = _web;
    if (web == null || _progress < 1) return;
    final paths = [..._new];
    try {
      final files = [
        for (final p in paths)
          {'name': _nameOf(p), 'data': base64Encode(await readLabelPdf(p))}
      ];
      final ok = await web.evaluateJavascript(
          source: 'window.soAddFiles ? (window.soAddFiles('
              '${jsonEncode(files)}), true) : false');
      if (ok != true) {
        if (mounted) toast(context, 'Sorter is old. Close and open the app.');
        return;
      }
      _done.addAll(paths);
      await _look();
    } catch (e) {
      if (mounted) toast(context, 'Could not add the file: $e');
    }
  }

  Widget _newBar() => Material(
        color: AppColors.green.withValues(alpha: 0.12),
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.download_done, color: AppColors.green),
          title: Text('${_new.length} new PDF in Downloads'),
          subtitle: Text(_new.map(_nameOf).join(', '),
              maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            TextButton(
                onPressed: () => setState(() {
                      _done.addAll(_new);
                      _new = const [];
                    }),
                child: const Text('Ignore')),
            FilledButton(onPressed: _addNew, child: const Text('Add labels')),
          ]),
        ),
      );

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_failed) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.wifi_off, size: 40, color: AppColors.muted),
          const SizedBox(height: 8),
          const Text('Could not open the label sorter. Check internet.'),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: () {
                setState(() => _failed = false);
                _web?.reload();
              },
              child: const Text('Try again')),
        ]),
      );
    }
    return Column(children: [
      if (_new.isNotEmpty) _newBar(),
      Expanded(child: Stack(children: [
      // A laptop touchpad sends pan events, which the web view does not take.
      Listener(
        onPointerPanZoomUpdate: (e) => _web?.evaluateJavascript(
            source: 'window.scrollBy(0, ${-e.panDelta.dy})'),
        child: InAppWebView(
        // Swipes scroll the sorter page, not the screen around it.
        gestureRecognizers: {
          Factory<VerticalDragGestureRecognizer>(
              () => VerticalDragGestureRecognizer()),
        },
        initialUrlRequest: URLRequest(url: WebUri(labelSorterUrl)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          allowFileAccess: true,
          cacheEnabled: true,
        ),
        onWebViewCreated: (c) {
          _web = c;
          c.addJavaScriptHandler(
            handlerName: 'saveFile',
            callback: (args) async {
              try {
                final name = args[0] as String;
                final bytes = base64Decode(args[1] as String);
                return await saveLabelFile(name, bytes);
              } catch (e) {
                if (context.mounted) toast(context, 'Save failed: $e');
                return null;
              }
            },
          );
          c.addJavaScriptHandler(
            handlerName: 'orders',
            callback: (args) async {
              try {
                final added = await saveLabelOrders(args[0] as List);
                if (context.mounted && added > 0) {
                  toast(context, '$added orders added from labels');
                }
              } catch (e) {
                if (context.mounted) toast(context, 'Orders not saved: $e');
              }
              return null;
            },
          );
          c.addJavaScriptHandler(
            handlerName: 'labels',
            callback: (args) async {
              try {
                return await saveLabels(args[0] as List);
              } catch (e) {
                if (context.mounted) toast(context, 'Labels not saved: $e');
                return null;
              }
            },
          );
          c.addJavaScriptHandler(
            handlerName: 'summary',
            callback: (args) {
              final list = (args.isNotEmpty ? args[0] : null) as List? ?? [];
              var n = 0;
              for (final g in list) {
                n += ((g as Map)['orders'] as num? ?? 0).toInt();
              }
              if (context.mounted) toast(context, '$n labels sorted');
              return null;
            },
          );
        },
        onLoadStop: (c, _) async {
          try {
            final m = jsonEncode(await labelMasters());
            await c.evaluateJavascript(
                source: 'window.soMasters && window.soMasters($m)');
          } catch (e) {
            debugPrint('label masters: $e');
          }
        },
        onProgressChanged: (_, p) => setState(() => _progress = p / 100),
        onReceivedError: (_, req, __) {
          if (req.isForMainFrame ?? false) setState(() => _failed = true);
        },
      )),
      if (_progress < 1) LinearProgressIndicator(value: _progress),
    ])),
    ]);
  }
}
