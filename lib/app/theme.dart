import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// One visual system, three products.
///
/// Each role gets its own accent so a user always knows, at a glance, which of
/// the three Mindrions they are looking at — but the structure, spacing and type
/// are identical, so it reads as one app rather than three bolted together.
class AppTheme {
  const AppTheme._();

  // Shared spine
  static const ink = Color(0xFF0B1020);
  static const inkSoft = Color(0xFF5A6178);
  static const inkFaint = Color(0xFF8B92A8);
  static const surface = Color(0xFFF7F8FC);
  static const card = Colors.white;
  static const hairline = Color(0xFFE8EAF2);

  // Role accents
  static const student = Color(0xFF6C5CE7); // violet — the twin
  static const teacher = Color(0xFF0EA5A4); // teal — the classroom
  static const parent = Color(0xFFF0803C); // amber — the family

  // Semantics. Used for mastery, retention and wellbeing alike, so "red" always
  // means the same thing wherever it appears.
  static const critical = Color(0xFFE5484D);
  static const warning = Color(0xFFF5A524);
  static const good = Color(0xFF17A672);
  static const info = Color(0xFF3B82F6);

  static Color accentFor(String role) => switch (role) {
        'teacher' => teacher,
        'parent' => parent,
        _ => student,
      };

  /// Maps any 0..1 score to the same colour scale everywhere in the app.
  static Color scale(double value) {
    if (value >= 0.8) return good;
    if (value >= 0.55) return info;
    if (value >= 0.35) return warning;
    return critical;
  }

  static ThemeData of(String role) {
    final accent = accentFor(role);

    final base = ColorScheme.fromSeed(
      seedColor: accent,
      primary: accent,
      surface: surface,
      error: critical,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: base,
      scaffoldBackgroundColor: surface,
      textTheme: _text,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        titleTextStyle: GoogleFonts.plusJakartaSans(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: ink,
          letterSpacing: -0.4,
        ),
        iconTheme: const IconThemeData(color: ink),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: hairline),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.plusJakartaSans(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          minimumSize: const Size(0, 52),
          side: const BorderSide(color: hairline),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.plusJakartaSans(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          textStyle: GoogleFonts.plusJakartaSans(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        border: _border(hairline),
        enabledBorder: _border(hairline),
        focusedBorder: _border(accent, width: 1.6),
        errorBorder: _border(critical),
        focusedErrorBorder: _border(critical, width: 1.6),
        labelStyle: GoogleFonts.plusJakartaSans(color: inkSoft, fontSize: 14),
        floatingLabelStyle: GoogleFonts.plusJakartaSans(color: accent, fontSize: 14),
        prefixIconColor: inkFaint,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        indicatorColor: accent.withValues(alpha: 0.12),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => GoogleFonts.plusJakartaSans(
            fontSize: 11.5,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? accent : inkFaint,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 23,
            color: states.contains(WidgetState.selected) ? accent : inkFaint,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface,
        side: const BorderSide(color: hairline),
        labelStyle: GoogleFonts.plusJakartaSans(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: inkSoft,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
      dividerTheme: const DividerThemeData(color: hairline, thickness: 1, space: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accent,
        linearTrackColor: accent.withValues(alpha: 0.12),
        linearMinHeight: 8,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        contentTextStyle: GoogleFonts.plusJakartaSans(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  static OutlineInputBorder _border(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  static TextTheme get _text {
    final display = GoogleFonts.plusJakartaSansTextTheme();
    return display.copyWith(
      displaySmall: GoogleFonts.plusJakartaSans(
          fontSize: 32, fontWeight: FontWeight.w800, color: ink, letterSpacing: -1),
      headlineMedium: GoogleFonts.plusJakartaSans(
          fontSize: 26, fontWeight: FontWeight.w800, color: ink, letterSpacing: -0.8),
      headlineSmall: GoogleFonts.plusJakartaSans(
          fontSize: 21, fontWeight: FontWeight.w700, color: ink, letterSpacing: -0.5),
      titleLarge: GoogleFonts.plusJakartaSans(
          fontSize: 17, fontWeight: FontWeight.w700, color: ink, letterSpacing: -0.3),
      titleMedium: GoogleFonts.plusJakartaSans(
          fontSize: 15, fontWeight: FontWeight.w700, color: ink),
      bodyLarge: GoogleFonts.plusJakartaSans(
          fontSize: 15, fontWeight: FontWeight.w500, color: ink, height: 1.5),
      bodyMedium: GoogleFonts.plusJakartaSans(
          fontSize: 14, fontWeight: FontWeight.w500, color: inkSoft, height: 1.55),
      bodySmall: GoogleFonts.plusJakartaSans(
          fontSize: 12.5, fontWeight: FontWeight.w500, color: inkFaint, height: 1.45),
      labelLarge: GoogleFonts.plusJakartaSans(
          fontSize: 13, fontWeight: FontWeight.w700, color: ink),
      labelSmall: GoogleFonts.plusJakartaSans(
          fontSize: 11, fontWeight: FontWeight.w700, color: inkFaint, letterSpacing: 0.4),
    );
  }
}

/// Spacing scale. Using these instead of raw numbers is what keeps the three
/// dashboards visually identical in rhythm.
class Gap {
  const Gap._();
  static const xs = SizedBox(height: 4, width: 4);
  static const s = SizedBox(height: 8, width: 8);
  static const m = SizedBox(height: 12, width: 12);
  static const l = SizedBox(height: 16, width: 16);
  static const xl = SizedBox(height: 24, width: 24);
  static const xxl = SizedBox(height: 32, width: 32);
}
