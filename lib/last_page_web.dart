// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

/// The page open before the browser was refreshed, in this tab.
String lastPage() => html.window.sessionStorage['page'] ?? '';
void keepPage(String page) => html.window.sessionStorage['page'] = page;
