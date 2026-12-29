import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// app.sellorganise.online/?phone=1 shows the phone app on a PC, to compare.
final bool phoneView =
    kIsWeb && Uri.base.queryParameters.containsKey('phone');

/// A phone-sized screen in the middle of the window.
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.of(context);
    final size = Size(390, (window.size.height - 24).clamp(500.0, 844.0));
    return ColoredBox(
      color: const Color(0xFF1B1B33),
      child: Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: SizedBox.fromSize(
            size: size,
            child: MediaQuery(
                data: window.copyWith(size: size), child: child),
          ),
        ),
      ),
    );
  }
}
