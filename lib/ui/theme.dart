import 'dart:ui';

import 'package:flutter/material.dart';

/// Monochrome Obsidian & Architectural Frosted Glass design system for Aarogya.
class Mq {
  // Semantic status colors (used strictly for health metrics, quality dots & alerts).
  static const Color good = Color(0xFF22C55E);
  static const Color ok = Color(0xFFF59E0B);
  static const Color bad = Color(0xFFEF4444);
  static const Color neutral = Color(0xFF7B8496);

  // Monochrome black & white accents matching the Aarogya logo.
  static const Color accentDark = Color(0xFFFFFFFF);
  static const Color accentLight = Color(0xFF111111);

  // Macro & telemetry indicator accents (muted, high-contrast on obsidian/white).
  static const Color cyan = Color(0xFF38BDF8);
  static const Color indigo = Color(0xFF818CF8);
  static const Color mint = accentDark; // kept alias only for compatibility if referenced

  static Color quality(String q) => q == 'good' ? good : (q == 'bad' ? bad : ok);
  static Color verdict(String v) => v == 'healthy' ? good : (v == 'unfit' ? bad : neutral);

  static String verdictLabel(String v) =>
      v == 'healthy' ? 'Healthy' : (v == 'unfit' ? 'Unfit' : 'Not logged');

  static bool isDark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;

  static Color accent(BuildContext context) => isDark(context) ? accentDark : accentLight;

  static Color glassBorder(BuildContext context, {Color? tint}) {
    if (tint != null) return tint.withAlpha(isDark(context) ? 75 : 95);
    return isDark(context)
        ? Colors.white.withAlpha(26)
        : Colors.black.withAlpha(18);
  }

  static Color glassSubtleBorder(BuildContext context) =>
      isDark(context) ? Colors.white.withAlpha(16) : Colors.black.withAlpha(12);

  static Color glassSurface(BuildContext context, {int? darkAlpha, int? lightAlpha}) =>
      isDark(context)
          ? Colors.white.withAlpha(darkAlpha ?? 12)
          : Colors.white.withAlpha(lightAlpha ?? 220);

  static Color sheetBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF0C0C0E) : const Color(0xFFF6F6F7);

  static ThemeData theme(Brightness b) {
    final dark = b == Brightness.dark;
    final bg = dark ? const Color(0xFF000000) : const Color(0xFFF6F6F7);
    final surface = dark ? const Color(0xFF0D0D0F) : Colors.white;
    final dialogBg = dark ? const Color(0xFF0F0F12) : Colors.white;
    final primary = dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
    final onPrimary = dark ? const Color(0xFF000000) : Colors.white;
    final accentColor = dark ? accentDark : accentLight;

    final cs = ColorScheme(
      brightness: b,
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: dark ? const Color(0xFF1F1F23) : const Color(0xFFE8E8EC),
      onPrimaryContainer: primary,
      secondary: accentColor,
      onSecondary: onPrimary,
      secondaryContainer: dark ? Colors.white.withAlpha(24) : Colors.black.withAlpha(16),
      onSecondaryContainer: dark ? Colors.white : Colors.black,
      tertiary: dark ? const Color(0xFFD4D4D8) : const Color(0xFF3F3F46),
      onTertiary: onPrimary,
      error: bad,
      onError: Colors.white,
      surface: surface,
      onSurface: dark ? const Color(0xFFF5F5F7) : const Color(0xFF0B0B0D),
      onSurfaceVariant: dark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B),
      surfaceContainerHighest: dark ? const Color(0xFF17171B) : const Color(0xFFECECEF),
      outline: dark ? Colors.white.withAlpha(34) : Colors.black.withAlpha(28),
      outlineVariant: dark ? Colors.white.withAlpha(18) : Colors.black.withAlpha(14),
    );

    final borderSide = BorderSide(
      color: dark ? Colors.white.withAlpha(20) : Colors.black.withAlpha(16),
      width: 1,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: cs,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      hintColor: dark ? const Color(0xFF8E8E98) : const Color(0xFF6B7280),
      dividerColor: dark ? Colors.white.withAlpha(16) : Colors.black.withAlpha(14),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: cs.onSurface,
        titleTextStyle: TextStyle(
          fontSize: 21,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
          color: cs.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: borderSide,
        ),
      ),
      dialogTheme: DialogThemeData(
        elevation: 0,
        backgroundColor: dialogBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: dark ? Colors.white.withAlpha(26) : Colors.black.withAlpha(16),
            width: 1,
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        elevation: 0,
        backgroundColor: dialogBg,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: Colors.black.withAlpha(145),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? const Color(0xFF1C1C20) : const Color(0xFF111113),
        contentTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? Colors.white.withAlpha(10) : const Color(0xFFF1F1F3),
        contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: borderSide,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: borderSide,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accentColor, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: bad, width: 1.3),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: cs.primary,
          foregroundColor: cs.onPrimary,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: cs.onSurface,
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
          side: BorderSide(
            color: dark ? Colors.white.withAlpha(32) : Colors.black.withAlpha(24),
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accentColor,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: borderSide,
        backgroundColor: dark ? Colors.white.withAlpha(10) : Colors.white,
        selectedColor: accentColor.withAlpha(dark ? 45 : 28),
        labelStyle: TextStyle(color: cs.onSurface, fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        elevation: 4,
        color: dialogBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: borderSide,
        ),
      ),
    );
  }
}

class GlassBlur {
  static ImageFilter subtle([double sigma = 14]) =>
      ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
}
