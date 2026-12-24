import 'dart:math' as math;

import 'package:flutter/material.dart';

/// SellOrganise premium look: ivory canvas, black panels, champagne gold.
class AppColors {
  static const ink = Color(0xFF121116);
  static const ink2 = Color(0xFF23212B);
  static const primary = Color(0xFF86601C); // deep gold, readable on white
  static const primaryDark = Color(0xFF634610);
  static const accent = Color(0xFFE9C97F); // champagne, on black
  static const mint = Color(0xFFF5ECD6); // soft gold tint
  static const bg = Color(0xFFF7F5F0);
  static const border = Color(0xFFE9E3D6);
  static const text = Color(0xFF17151C);
  static const muted = Color(0xFF746F66);
  static const green = Color(0xFF0F7A55);
  static const amber = Color(0xFFC2710C);
  static const red = Color(0xFFC62F45);
  static const blue = Color(0xFF2F5FA8);
  static const violet = Color(0xFF6B4FA0);

  /// Gold metal. Put [ink] text and icons on it, not white.
  static const brand = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFF6E2AE), Color(0xFFE0BB68), Color(0xFFC0913B)]);
  static const night = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF0C0B10), Color(0xFF1C1A23), Color(0xFF2E2718)]);
  static const softShadow = [
    BoxShadow(color: Color(0x1F2A2210), blurRadius: 30, offset: Offset(0, 12)),
  ];
}

/// Fades and slides its child in once, when it first appears.
class Appear extends StatelessWidget {
  const Appear({super.key, required this.child, this.order = 0});
  final Widget child;

  /// Later items start a little later.
  final int order;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return child;
    final wait = 60 * order.clamp(0, 8);
    final total = 320 + wait;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(wait / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (_, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(
            offset: Offset(0, 16 * (1 - v)), child: child),
      ),
    );
  }
}

/// Lifts a little when the mouse is over it.
class HoverLift extends StatefulWidget {
  const HoverLift({super.key, required this.child});
  final Widget child;

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  bool _on = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _on = true),
        onExit: (_) => setState(() => _on = false),
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          offset: Offset(0, _on ? -0.025 : 0),
          child: widget.child,
        ),
      );
}

/// Colour per marketplace, picked from the account name.
Color channelColor(String account) {
  final a = account.toLowerCase();
  if (a.contains('flipkart')) return const Color(0xFF2874F0);
  if (a.contains('amazon')) return const Color(0xFFFF9900);
  if (a.contains('meesho')) return const Color(0xFFE2367E);
  if (a.contains('etsy')) return const Color(0xFFF1641E);
  if (a.contains('shopify')) return const Color(0xFF5E8E3E);
  return AppColors.muted;
}

String channelShort(String account) {
  final a = account.toLowerCase();
  if (a.contains('flipkart')) return 'FK';
  if (a.contains('amazon')) return 'AZ';
  if (a.contains('meesho')) return 'MS';
  if (a.contains('etsy')) return 'ET';
  if (a.contains('shopify')) return 'SH';
  return 'ALL';
}

ThemeData appTheme() {
  const font = 'Jakarta';
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFFC0913B),
  ).copyWith(
    primary: AppColors.primary,
    onPrimary: Colors.white,
    primaryContainer: AppColors.mint,
    onPrimaryContainer: AppColors.primaryDark,
    secondaryContainer: AppColors.mint,
    onSecondaryContainer: AppColors.ink,
    surface: Colors.white,
    onSurface: AppColors.text,
    onSurfaceVariant: AppColors.muted,
    outline: const Color(0xFFCFC6B2),
    outlineVariant: AppColors.border,
    surfaceContainerLow: Colors.white,
    surfaceContainer: Colors.white,
    surfaceContainerHigh: Colors.white,
    surfaceContainerHighest: const Color(0xFFF1EEE6),
    surfaceTint: Colors.transparent,
  );
  final radius = BorderRadius.circular(12);
  RoundedRectangleBorder round(double r, {Color? line}) =>
      RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(r),
          side: line == null ? BorderSide.none : BorderSide(color: line));
  OutlineInputBorder field(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: radius, borderSide: BorderSide(color: c, width: w));
  const strong = TextStyle(
      fontFamily: font, fontWeight: FontWeight.w700, fontSize: 13.5);

  return ThemeData(
    useMaterial3: true,
    fontFamily: font,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    canvasColor: Colors.white,
    dividerColor: AppColors.border,
    splashFactory: InkSparkle.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
    }),
    dividerTheme: const DividerThemeData(color: AppColors.border, space: 1),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.ink,
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
          fontFamily: font,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: Colors.white),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shadowColor: const Color(0x1F2A2210),
      elevation: 2,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: round(16, line: AppColors.border),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: AppColors.primary,
      titleTextStyle: TextStyle(
          fontFamily: font,
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
          color: AppColors.text),
      subtitleTextStyle: TextStyle(
          fontFamily: font, fontSize: 12.5, color: AppColors.muted),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      prefixIconColor: AppColors.primary,
      floatingLabelStyle: const TextStyle(color: AppColors.primary),
      border: field(AppColors.border),
      enabledBorder: field(AppColors.border),
      focusedBorder: field(const Color(0xFFC0913B), 1.6),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.ink,
        foregroundColor: AppColors.accent,
        textStyle: strong,
        shape: round(12),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.ink,
        backgroundColor: Colors.white,
        textStyle: strong,
        shape: round(12),
        side: const BorderSide(color: Color(0xFFD9CCAA)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
            foregroundColor: AppColors.primary,
            textStyle: strong,
            shape: round(10))),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.ink,
        selectedBackgroundColor: AppColors.ink,
        selectedForegroundColor: AppColors.accent,
        side: const BorderSide(color: Color(0xFFD9CCAA)),
        textStyle: strong,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: AppColors.ink,
      foregroundColor: AppColors.accent,
      extendedTextStyle: strong,
      shape: round(16, line: const Color(0xFFC0913B)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.ink,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppColors.accent,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          color: s.contains(WidgetState.selected)
              ? AppColors.ink
              : Colors.white70)),
      labelTextStyle: const WidgetStatePropertyAll(TextStyle(
          fontFamily: font,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: AppColors.accent)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: AppColors.mint,
      checkmarkColor: AppColors.primary,
      labelStyle: const TextStyle(
          fontFamily: font,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.text),
      side: const BorderSide(color: AppColors.border),
      shape: round(10),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? AppColors.ink : null),
      checkColor: const WidgetStatePropertyAll(AppColors.accent),
      side: const BorderSide(color: Color(0xFFB9AE93), width: 1.5),
      shape: round(5),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? AppColors.accent : Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected)
              ? AppColors.ink
              : const Color(0xFFD8D2C4)),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme:
        const ProgressIndicatorThemeData(color: Color(0xFFC0913B)),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: round(14, line: AppColors.border),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
          color: AppColors.ink, borderRadius: BorderRadius.circular(8)),
      textStyle: const TextStyle(
          fontFamily: font, fontSize: 12, color: AppColors.accent),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.ink,
      behavior: SnackBarBehavior.floating,
      contentTextStyle: const TextStyle(fontFamily: font, color: Colors.white),
      actionTextColor: AppColors.accent,
      shape: round(12),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: round(20, line: AppColors.border),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
    ),
  );
}

/// App mark: ink square with an emerald stack.
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 40});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: AppColors.brand,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Center(
        child: Icon(Icons.layers_rounded,
            color: AppColors.ink, size: size * 0.6),
      ),
    );
  }
}

/// White panel with optional heading and action.
class AppCard extends StatelessWidget {
  const AppCard(
      {super.key,
      this.title,
      this.subtitle,
      this.trailing,
      required this.child,
      this.padding = const EdgeInsets.fromLTRB(18, 4, 18, 18)});
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 10, 10),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title!,
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.text)),
                      if (subtitle != null)
                        Text(subtitle!,
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.muted)),
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ]),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// Small round-cornered action button.
class ActionPill extends StatelessWidget {
  const ActionPill(
      {super.key,
      required this.icon,
      required this.label,
      this.onTap,
      this.dark = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final fg = dark ? Colors.white : AppColors.ink;
    return Material(
      color: dark ? Colors.white.withValues(alpha: 0.14) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: dark
                ? Colors.white.withValues(alpha: 0.25)
                : AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(fontWeight: FontWeight.w600, color: fg)),
          ]),
        ),
      ),
    );
  }
}

/// One line in the "Needs attention" list.
class AttentionRow extends StatelessWidget {
  const AttentionRow(
      {super.key,
      required this.icon,
      required this.color,
      required this.title,
      required this.text,
      this.onTap});
  final IconData icon;
  final Color color;
  final String title;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 19, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(text,
                    style:
                        const TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.muted),
        ]),
      ),
    );
  }
}

/// Horizontal bars, one per row: label, bar, value.
class BarList extends StatelessWidget {
  const BarList({super.key, required this.rows, this.format});
  final List<(String, num, Color)> rows;
  final String Function(num)? format;

  @override
  Widget build(BuildContext context) {
    final maxV = rows.fold<num>(0, (a, r) => math.max(a, r.$2.abs()));
    return Column(children: [
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                    child: Text(r.$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600))),
                Text(format == null ? r.$2.toStringAsFixed(0) : format!(r.$2),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(
                      begin: 0,
                      end: maxV == 0 ? 0 : (r.$2.abs() / maxV).toDouble()),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => LinearProgressIndicator(
                    value: v,
                    minHeight: 9,
                    color: r.$3,
                    backgroundColor: AppColors.bg,
                  ),
                ),
              ),
            ],
          ),
        ),
    ]);
  }
}

/// Half-ring gauge for a percentage (e.g. return rate).
class Gauge extends StatelessWidget {
  const Gauge(
      {super.key,
      required this.percent,
      required this.label,
      required this.color,
      this.size = 170});
  final double percent; // 0..100
  final String label;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size * 0.62,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: percent.clamp(0, 100) / 100),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, v, child) =>
            CustomPaint(painter: _GaugePainter(v, color), child: child),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${percent.toStringAsFixed(0)}%',
                style: TextStyle(
                    fontSize: 26, fontWeight: FontWeight.w800, color: color)),
            Text(label,
                style: const TextStyle(fontSize: 11, color: AppColors.muted)),
          ]),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter(this.value, this.color);
  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.09;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke,
        size.width - stroke);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = AppColors.border;
    canvas.drawArc(rect, math.pi, math.pi, false, p);
    if (value > 0) {
      p.color = color;
      canvas.drawArc(rect, math.pi, math.pi * value, false, p);
    }
  }

  @override
  bool shouldRepaint(covariant _GaugePainter old) =>
      old.value != value || old.color != color;
}

String greeting() {
  final h = DateTime.now().hour;
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  return 'Good evening';
}

String nameFromEmail(String? email) {
  if (email == null || email.isEmpty) return 'there';
  final n = email.split('@').first.replaceAll(RegExp(r'[._\d]+'), ' ').trim();
  if (n.isEmpty) return 'there';
  return n[0].toUpperCase() + n.substring(1);
}
