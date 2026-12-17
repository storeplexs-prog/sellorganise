// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';

bool _registered = false;

/// Shows the label sorter page inside the website app (same site, so
/// downloads work straight from the page).
Widget labelSorterFrame(String url) {
  if (!_registered) {
    ui_web.platformViewRegistry.registerViewFactory('so-label-sorter', (int id) {
      return html.IFrameElement()
        ..src = url
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%';
    });
    _registered = true;
  }
  return const HtmlElementView(viewType: 'so-label-sorter');
}
