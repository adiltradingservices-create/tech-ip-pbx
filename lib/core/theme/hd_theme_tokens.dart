import 'package:flutter/material.dart';

class HdThemeTokens {
  // Core Brand & High-Contrast Surfaces
  static const Color obsidianNav = Color(0xFF070B14);
  static const Color slateSurfaceDark = Color(0xFF0F172A);
  static const Color cardDark = Color(0xFF131C31);
  static const Color canvasLight = Color(0xFFF4F7FB);
  static const Color cardLight = Color(0xFFFFFFFF);

  // Semantic Accents
  static const Color royalBlue = Color(0xFF1D4ED8);
  static const Color electricCyan = Color(0xFF0EA5E9);
  static const Color emeraldLive = Color(0xFF10B981);
  static const Color amberWarn = Color(0xFFF59E0B);
  static const Color crimsonAlert = Color(0xFFEF4444);

  // Layout Geometry
  static const double radiusSm = 10.0;
  static const double radiusMd = 14.0;
  static const double radiusLg = 18.0;
  static const double radiusXl = 22.0;

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color canvasBg(BuildContext context) =>
      isDark(context) ? slateSurfaceDark : canvasLight;

  static Color cardBg(BuildContext context) =>
      isDark(context) ? cardDark : cardLight;

  static Color hairlineBorder(BuildContext context) => isDark(context)
      ? Colors.white.withValues(alpha: 0.10)
      : const Color(0xFF0F172A).withValues(alpha: 0.08);

  static Color textPrimary(BuildContext context) =>
      isDark(context) ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);

  static Color textSecondary(BuildContext context) =>
      isDark(context) ? const Color(0xFF94A3B8) : const Color(0xFF475569);

  static LinearGradient heroHeaderGradient(Color primaryAccent) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFF0B1120),
          Color.lerp(const Color(0xFF0F172A), primaryAccent, 0.45)!,
          primaryAccent,
        ],
      );

  static BoxDecoration hdCardDecoration(BuildContext context,
      {double radius = radiusLg, bool elevated = true}) {
    final dark = isDark(context);
    return BoxDecoration(
      color: cardBg(context),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: hairlineBorder(context), width: 1),
      boxShadow: elevated
          ? [
              BoxShadow(
                color: dark
                    ? Colors.black.withValues(alpha: 0.35)
                    : const Color(0xFF0F172A).withValues(alpha: 0.05),
                blurRadius: dark ? 18 : 14,
                offset: const Offset(0, 6),
              ),
            ]
          : null,
    );
  }

  static ThemeData buildHdTheme({
    required Color seedColor,
    required Brightness brightness,
  }) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
      primary: seedColor,
      secondary: electricCyan,
      surface: dark ? cardDark : cardLight,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: dark ? slateSurfaceDark : canvasLight,
      cardTheme: CardThemeData(
        color: dark ? cardDark : cardLight,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLg),
          side: BorderSide(
            color: dark
                ? Colors.white.withValues(alpha: 0.10)
                : const Color(0xFF0F172A).withValues(alpha: 0.08),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark
            ? Colors.white.withValues(alpha: 0.05)
            : const Color(0xFFF8FAFC),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(
            color: dark
                ? Colors.white.withValues(alpha: 0.12)
                : const Color(0xFFCBD5E1),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(
            color: dark
                ? Colors.white.withValues(alpha: 0.12)
                : const Color(0xFFCBD5E1),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(color: seedColor, width: 1.6),
        ),
      ),
    );
  }
}