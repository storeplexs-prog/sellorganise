// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:convert';
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import '../import_orders.dart';
import '../label_store.dart';

bool _registered = false;

/// Shows the label sorter page inside the website app (same site, so
/// downloads work straight from the page).
Widget labelSorterFrame(String url) {
  if (!_registered) {
    ui_web.platformViewRegistry.registerViewFactory('so-label-sorter', (int id) {
      final frame = html.IFrameElement();
      frame.onLoad.listen((_) async {
        try {
          frame.contentWindow?.postMessage(
              jsonEncode({'so': 'masters', ...await labelMasters()}),
              html.window.location.origin);
        } catch (_) {}
      });
      html.window.onMessage.listen((e) async {
        final d = e.data;
        if (e.origin != html.window.location.origin || d is! String) return;
        try {
          final m = jsonDecode(d);
          if (m is Map && m['so'] == 'labels') {
            await saveLabels(m['rows'] as List);
          }
          if (m is Map && m['so'] == 'orders') {
            await saveLabelOrders(m['rows'] as List);
          }
        } catch (_) {}
      });
      return frame
        ..src = url
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%';
    });
    _registered = true;
  }
  return const HtmlElementView(viewType: 'so-label-sorter');
}
