import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';

/// Page heading like the order pages: title, a settings gear and buttons.
class PageHead extends StatelessWidget {
  const PageHead(this.title,
      {super.key, this.onSettings, this.actions = const []});
  final String title;
  final VoidCallback? onSettings;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w800)),
                if (onSettings != null)
                  IconButton(
                      tooltip: 'Settings',
                      onPressed: onSettings,
                      icon: const Icon(Icons.settings,
                          size: 20, color: AppColors.primary)),
              ]),
              Wrap(spacing: 8, runSpacing: 8, children: actions),
            ]),
      );
}

/// Date and time as the order pages show it, '-' when not known.
String whenText(num ms) {
  if (ms <= 0) return '-';
  final d = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  String two(int v) => v.toString().padLeft(2, '0');
  return '${ymd(d)} ${two(d.hour)}:${two(d.minute)}';
}

/// The day of a saved time, '' when not known.
String dayOfTime(dynamic ms) => n(ms) <= 0
    ? ''
    : ymd(DateTime.fromMillisecondsSinceEpoch(n(ms).toInt()));

/// Earliest (or with [last], latest) saved time under [key], 0 when none.
num timeOf(Iterable<Map<String, dynamic>> orders, String key,
    {bool last = false}) {
  num found = 0;
  for (final o in orders) {
    final v = n(o[key]);
    if (v > 0 && (found == 0 || (last ? v > found : v < found))) found = v;
  }
  return found;
}

/// A small cell of text.
Widget cellText(String text, {bool bold = false}) => Text(
      text.isEmpty ? '-' : text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
          fontSize: 12.5,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400),
    );
