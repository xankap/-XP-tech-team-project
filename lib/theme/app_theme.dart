import 'package:flutter/material.dart';

enum GlassStrength { subtle, standard, strong }

class AppTheme {
  static const Color corporateBlue = Color(0xFF0D47A1);
  static const Color skyBlue = Color(0xFF1976D2);
  static const Color lightBlue = Color(0xFFBBDEFB);
  static const Color accentBlue = Color(0xFF42A5F5);
  static const Color cleanWhite = Color(0xFFFFFFFF);
  static const Color offWhite = Color(0xFFF5F8FF);
  static const Color cardBackground = Color(0xFFFFFFFF);

  static const Color statusOK = Color(0xFF2E7D32);
  static const Color statusWarning = Color(0xFFF57F17);
  static const Color statusCritical = Color(0xFFC62828);
  static const Color statusUnknown = Color(0xFF757575);

  static const Color textPrimary = Color(0xFF1A237E);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textMuted = Color(0xFF90A4AE);

  static const Color darkBg = Color(0xFF0B1220);
  static const Color darkSurface = Color(0xFF121A2B);
  static const Color darkCard = Color(0xFF182338);

  // ── Liquid Glass Tokens (single source of truth) ──────────────────────────
  static const double glassBlurSmall = 10.0;
  static const double glassBlurMedium = 20.0;
  static const double glassBlurLarge = 34.0;

  static const double glassRadiusCard = 24.0;
  static const double glassRadiusNav = 26.0;
  static const double glassRadiusInput = 16.0;
  static const double glassRadiusPill = 999.0;

  static const Duration glassMotionFast = Duration(milliseconds: 150);
  static const Duration glassMotionNormal = Duration(milliseconds: 220);

  static double glassAlpha(bool isDark, GlassStrength strength) {
    switch (strength) {
      case GlassStrength.subtle:
        return isDark ? 0.12 : 0.10;
      case GlassStrength.standard:
        return isDark ? 0.20 : 0.16;
      case GlassStrength.strong:
        return isDark ? 0.30 : 0.26;
    }
  }

  static Color glassFill(bool isDark, [GlassStrength strength = GlassStrength.standard]) {
    final base = isDark ? const Color(0xFF1A2E52) : const Color(0xFFEAF2FF);
    return base.withValues(alpha: glassAlpha(isDark, strength));
  }

  static Color glassHighlightTop(bool isDark) =>
      Colors.white.withValues(alpha: isDark ? 0.42 : 0.65);

  static Color glassBorderHairline(bool isDark) =>
      Colors.white.withValues(alpha: isDark ? 0.18 : 0.48);

  static List<BoxShadow> glassShadow(bool isDark, {bool elevated = false}) => [
        BoxShadow(
          color: corporateBlue.withValues(
            alpha: isDark ? (elevated ? 0.42 : 0.28) : (elevated ? 0.18 : 0.11),
          ),
          blurRadius: elevated ? 32 : 22,
          offset: Offset(0, elevated ? 12 : 8),
          spreadRadius: -4,
        ),
      ];

  static BoxDecoration scaffoldBackdrop(bool isDark) => BoxDecoration(
        color: isDark ? darkBg : offWhite,
        gradient: RadialGradient(
          center: const Alignment(-0.6, -0.8),
          radius: 1.4,
          colors: isDark
              ? [const Color(0xFF13223D), darkBg]
              : [const Color(0xFFE3EEFF), offWhite],
        ),
      );

  static ThemeData get light => _build(Brightness.light);
  static ThemeData get dark => _build(Brightness.dark);

  // Backward-compatible alias used across existing screens
  static ThemeData get theme => light;

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: corporateBlue,
      brightness: brightness,
      primary: isDark ? accentBlue : corporateBlue,
      secondary: skyBlue,
      surface: isDark ? darkSurface : offWhite,
      onPrimary: cleanWhite,
      onSurface: isDark ? const Color(0xFFE8EEF8) : const Color(0xFF1A237E),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark ? darkBg : offWhite,
      appBarTheme: AppBarTheme(
        backgroundColor: isDark
            ? const Color(0xFF121E36).withValues(alpha: 0.72)
            : corporateBlue.withValues(alpha: 0.84),
        foregroundColor: cleanWhite,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: cleanWhite,
          letterSpacing: 0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: isDark
            ? const Color(0xFF182742).withValues(alpha: 0.72)
            : Colors.white.withValues(alpha: 0.78),
        elevation: 0,
        shadowColor: corporateBlue.withValues(alpha: isDark ? 0.35 : 0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(glassRadiusCard),
          side: BorderSide(color: glassBorderHairline(isDark), width: 0.8),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.transparent,
        selectedItemColor: isDark ? accentBlue : corporateBlue,
        unselectedItemColor: const Color(0xFF90A4AE),
        selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11),
        elevation: 0,
        type: BottomNavigationBarType.fixed,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark
            ? const Color(0xFF132038).withValues(alpha: 0.90)
            : Colors.white.withValues(alpha: 0.90),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(glassRadiusCard),
          side: BorderSide(color: glassBorderHairline(isDark), width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isDark
            ? const Color(0xFF132038).withValues(alpha: 0.92)
            : Colors.white.withValues(alpha: 0.92),
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? const Color(0xFF1A2B4B).withValues(alpha: 0.92)
            : corporateBlue.withValues(alpha: 0.92),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: isDark ? accentBlue : corporateBlue,
          foregroundColor: cleanWhite,
          minimumSize: const Size(48, 48),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: glassFill(isDark, GlassStrength.subtle),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(glassRadiusInput)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(glassRadiusInput),
          borderSide: BorderSide(color: glassBorderHairline(isDark), width: 0.9),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(glassRadiusInput),
          borderSide: BorderSide(color: scheme.primary, width: 1.8),
        ),
      ),
    );
  }
}
