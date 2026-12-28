import 'package:flutter/material.dart';

/// Whether a message tells of something that did not work.
bool soundsWrong(String msg) => RegExp(
        r"\b(not|no|could not|couldn't|cannot|can't|error|needs|must|use a|fail\w*|refused|invalid|wrong|missing|enter|choose|tick|first)\b",
        caseSensitive: false)
    .hasMatch(msg);

OverlayEntry? _open;

/// A small card that pops in at the top, green when done and red when not,
/// and leaves by itself.
void showPopup(BuildContext context, String msg, {bool? wrong}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _open?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
      builder: (_) => _Popup(msg, wrong ?? soundsWrong(msg), () {
            if (_open != entry) return;
            entry.remove();
            _open = null;
          }));
  _open = entry;
  overlay.insert(entry);
}

class _Popup extends StatefulWidget {
  const _Popup(this.msg, this.wrong, this.gone);
  final String msg;
  final bool wrong;
  final VoidCallback gone;

  @override
  State<_Popup> createState() => _PopupState();
}

class _PopupState extends State<_Popup> with SingleTickerProviderStateMixin {
  /// The whole life of the card: in, stay, out. Longer for longer words.
  late final _life = AnimationController(
      vsync: this,
      duration: Duration(
          milliseconds: (2600 + widget.msg.length * 30).clamp(3000, 8000)))
    ..forward().whenComplete(widget.gone);

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.wrong ? const Color(0xFFD92D20) : const Color(0xFF079455);
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 14,
      left: 14,
      right: 14,
      child: Align(
        alignment: Alignment.topRight,
        child: AnimatedBuilder(
          animation: _life,
          builder: (context, child) {
            final ms = _life.value * _life.duration!.inMilliseconds;
            final left = _life.duration!.inMilliseconds - ms;
            final t = (ms / 350).clamp(0.0, 1.0);
            final out = (left / 250).clamp(0.0, 1.0);
            return Opacity(
              opacity: (t * out).clamp(0.0, 1.0),
              child: Transform.scale(
                  scale: 0.85 + 0.15 * Curves.easeOutBack.transform(t),
                  alignment: Alignment.topRight,
                  child: child),
            );
          },
          child: Material(
            elevation: 8,
            color: color,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: widget.gone,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(widget.wrong ? Icons.error : Icons.check_circle,
                        color: Colors.white, size: 20),
                    const SizedBox(width: 10),
                    Flexible(
                        child: Text(widget.msg,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600))),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
