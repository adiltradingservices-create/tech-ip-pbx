import 'package:flutter/material.dart';

class HdThemeTokens {
  // Brand & Executive Accents
  static const Color obsidianNav = Color(0xFF070C18);
  static const Color royalBlue = Color(0xFF2563EB);
  static const Color electricCyan = Color(0xFF0EA5E9);
  static const Color emeraldLive = Color(0xFF10B981);
  static const Color amberWarn = Color(0xFFF59E0B);
  static const Color crimsonAlert = Color(0xFFEF4444);

  // Midnight Dark Surfaces
  static const Color slateSurfaceDark = Color(0xFF060A14);
  static const Color cardDark = Color(0xFF0F1629);
  static const Color subtleDark = Color(0xFF172038);

  // Clean Light Surfaces
  static const Color canvasLight = Color(0xFFF4F7FB);
  static const Color cardLight = Color(0xFFFFFFFF);
  static const Color subtleLight = Color(0xFFEEF2F7);

  // Geometry
  static const double radiusSm = 10.0;
  static const double radiusMd = 14.0;
  static const double radiusLg = 20.0;
  static const double radiusXl = 28.0;

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color canvasBg(BuildContext context) =>
      isDark(context) ? slateSurfaceDark : canvasLight;

  static Color cardBg(BuildContext context) =>
      isDark(context) ? cardDark : cardLight;

  static Color subtleBg(BuildContext context) =>
      isDark(context) ? subtleDark : subtleLight;

  static Color navBg(BuildContext context) =>
      isDark(context) ? obsidianNav : cardLight;

  static Color hairlineBorder(BuildContext context) => isDark(context)
      ? Colors.white.withValues(alpha: 0.08)
      : const Color(0xFF0F172A).withValues(alpha: 0.07);

  static Color textPrimary(BuildContext context) =>
      isDark(context) ? const Color(0xFFF8FAFC) : const Color(0xFF0B1120);

  static Color textSecondary(BuildContext context) =>
      isDark(context) ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

  static LinearGradient heroHeaderGradient(Color primaryAccent) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFF070C18),
          Color.lerp(const Color(0xFF0F172A), primaryAccent, 0.55)!,
          primaryAccent,
        ],
      );

  static BoxDecoration hdCardDecoration(
    BuildContext context, {
    double radius = radiusLg,
    bool elevated = true,
  }) {
    final dark = isDark(context);
    return BoxDecoration(
      color: cardBg(context),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: hairlineBorder(context), width: 1),
      boxShadow: elevated
          ? [
              BoxShadow(
                color: dark
                    ? Colors.black.withValues(alpha: 0.42)
                    : const Color(0xFF0F172A).withValues(alpha: 0.045),
                blurRadius: dark ? 22 : 16,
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
    final surface = dark ? cardDark : cardLight;
    final canvas = dark ? slateSurfaceDark : canvasLight;
    final subtle = dark ? subtleDark : subtleLight;
    final border = dark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFF0F172A).withValues(alpha: 0.08);
    final fg = dark ? const Color(0xFFF8FAFC) : const Color(0xFF0B1120);
    final fgMuted = dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
      primary: seedColor,
      secondary: electricCyan,
      surface: surface,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      dividerTheme: DividerThemeData(
        color: border,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? obsidianNav : cardLight,
        foregroundColor: fg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: fg,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLg),
          side: BorderSide(color: border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        elevation: dark ? 16 : 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXl),
          side: BorderSide(color: border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        elevation: 12,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radiusXl)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: seedColor,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14.5,
            letterSpacing: -0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          side: BorderSide(color: border, width: 1.2),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: subtle,
        selectedColor: seedColor.withValues(alpha: dark ? 0.28 : 0.14),
        labelStyle: TextStyle(
          color: fg,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: fgMuted,
        textColor: fg,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: subtle,
        hintStyle: TextStyle(color: fgMuted, fontSize: 14),
        labelStyle: TextStyle(color: fgMuted, fontSize: 13.5),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(color: seedColor, width: 1.8),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? subtleDark : const Color(0xFF0F172A),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
        ),
      ),
    );
  }
}