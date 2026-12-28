// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

/// The page open before the browser was refreshed, in this tab.
/// A link such as ?page=Label%20Generation (from an email) wins, once.
String lastPage() {
  final asked = Uri.base.queryParameters['page'];
  if (asked != null && html.window.sessionStorage['asked'] != asked) {
    html.window.sessionStorage['asked'] = asked;
    return asked;
  }
  return html.window.sessionStorage['page'] ?? '';
}
void keepPage(String page) => html.window.sessionStorage['page'] = page;
