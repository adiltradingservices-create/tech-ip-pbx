import 'package:flutter/material.dart';
import '../core/theme/hd_theme_tokens.dart';

class CorporateTheme {
  static const Color brandNavy = Color(0xFF0B192C);
  static const Color brandBlue = Color(0xFF1D4ED8);
  static const Color brandCyan = Color(0xFF0EA5E9);
  static const Color brandIndigo = Color(0xFF1E3A8A);
  static const Color canvasBg = Color(0xFFF1F5F9);
  static const Color surfaceWhite = Color(0xFFFFFFFF);
  static const Color borderSubtle = Color(0xFFE2E8F0);
  static const Color slate900 = Color(0xFF0F172A);
  static const Color slate700 = Color(0xFF334155);
  static const Color slate500 = Color(0xFF64748B);
  static const Color emeraldLive = Color(0xFF10B981);

  // Midnight Executive Dark Palette
  static const Color darkCanvas = Color(0xFF070D19);
  static const Color darkSurface = Color(0xFF0F172A);
  static const Color darkSurfaceElevated = Color(0xFF1E293B);
  static const Color darkBorder = Color(0xFF1E293B);

  static const LinearGradient brandGradient = LinearGradient(
    colors: [Color(0xFF0B192C), Color(0xFF1D4ED8), Color(0xFF0284C7)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color cardColor(BuildContext context) =>
      isDark(context) ? darkSurface : surfaceWhite;

  static Color subtleFill(BuildContext context) =>
      isDark(context) ? darkSurfaceElevated : const Color(0xFFF8FAFC);

  static Color borderColor(BuildContext context) =>
      isDark(context) ? darkBorder : borderSubtle;

  static Color textPrimary(BuildContext context) =>
      isDark(context) ? Colors.white : slate900;

  static Color textSecondary(BuildContext context) =>
      isDark(context) ? const Color(0xFF94A3B8) : slate500;

  static bool isDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 820;

  static bool isCompactPhone(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 420;

  static double pagePadding(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w >= 1100) return 28;
    if (w >= 600) return 20;
    return 14;
  }

  static ThemeData buildTheme([Color? seedColor]) => HdThemeTokens.buildHdTheme(seedColor: seedColor ?? brandBlue, brightness: Brightness.light);

  static ThemeData lightTheme([Color? seedColor]) {
    final primary = seedColor ?? brandBlue;
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: canvasBg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        primary: primary,
        secondary: brandCyan,
        surface: surfaceWhite,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: surfaceWhite,
        foregroundColor: slate900,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: surfaceWhite,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: borderSubtle, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
      ),
    );
  }

  static ThemeData darkTheme([Color? seedColor]) {
    final primary = seedColor ?? brandCyan;
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: darkCanvas,
      colorScheme: ColorScheme.fromSeed(
        brightness: Brightness.dark,
        seedColor: primary,
        primary: primary,
        secondary: brandBlue,
        surface: darkSurface,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: darkSurface,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: darkSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: darkBorder, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkSurfaceElevated,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: darkBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: darkBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String label;
  const StatusBadge({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    final lower = label.toLowerCase();
    final isPositive = lower == 'registered' ||
        lower == 'online' ||
        lower == 'live' ||
        lower == 'active';
    final isWarn = lower.contains('connect') || lower == 'staging';

    final bg = isPositive
        ? const Color(0xFFDCFCE7)
        : (isWarn ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9));
    final fg = isPositive
        ? const Color(0xFF15803D)
        : (isWarn ? const Color(0xFFB45309) : CorporateTheme.slate700);
    final dot = isPositive
        ? const Color(0xFF16A34A)
        : (isWarn ? const Color(0xFFD97706) : const Color(0xFF94A3B8));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fg,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}