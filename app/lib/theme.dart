import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// Transparent status bar, so the screen colour shows behind the clock.
// Use lightStatusBar on dark screens, darkStatusBar on light ones.
const lightStatusBar = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
);
const darkStatusBar = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
);

class AppFonts {
  static const heading = 'Bricolage';
  static const body = 'Hind'; // also covers Devanagari
}

/// App colours: black soil + turmeric.
class AppColors {
  static const ink = Color(0xFF17211B);
  static const soil = Color(0xFF1C2A22);
  static const soil2 = Color(0xFF26382D);
  static const ground = Color(0xFFEFEFE9);
  static const card = Colors.white;
  static const line = Color(0xFFDCDED6);
  static const muted = Color(0xFF55605A);
  static const onSoilMuted = Color(0xFFB9C4BC);
  static const turmeric = Color(0xFFF0B429);
  static const turmericSoft = Color(0xFFFCEFC7);
  static const good = Color(0xFF276B3C);
  static const goodSoft = Color(0xFFE3F1E6);
  static const warn = Color(0xFF8F5100);
  static const warnSoft = Color(0xFFFBEBD3);
  static const bad = Color(0xFFA8321F);
  static const badSoft = Color(0xFFF8E1DC);
  static const rain = Color(0xFF1F5F8B);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.soil,
    primary: AppColors.soil,
    secondary: AppColors.turmeric,
    surface: AppColors.ground,
  );
  final radius = BorderRadius.circular(14);
  const heading = TextStyle(fontFamily: AppFonts.heading, color: AppColors.ink);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: AppFonts.body,
    textTheme: const TextTheme(
      headlineLarge: heading,
      headlineMedium: heading,
      headlineSmall: heading,
      titleLarge: heading,
    ),
    scaffoldBackgroundColor: AppColors.ground,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.ground,
      foregroundColor: AppColors.ink,
      elevation: 0,
      centerTitle: false,
      toolbarHeight: 66,
      systemOverlayStyle: darkStatusBar,
      titleTextStyle: TextStyle(
        fontFamily: AppFonts.heading,
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: AppColors.ink,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.turmeric,
        foregroundColor: AppColors.ink,
        minimumSize: const Size.fromHeight(54),
        textStyle: const TextStyle(fontFamily: AppFonts.body, fontSize: 17, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.ink,
        minimumSize: const Size.fromHeight(52),
        side: const BorderSide(color: AppColors.ink, width: 2),
        textStyle: const TextStyle(fontFamily: AppFonts.body, fontSize: 16, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ).copyWith(
        // A switched-off button gets a light border too, not a dark one around grey text.
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.disabled) ? AppColors.line : AppColors.ink,
            width: 2,
          ),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: radius, borderSide: const BorderSide(color: AppColors.line, width: 2)),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: const BorderSide(color: AppColors.line, width: 2)),
      focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: const BorderSide(color: AppColors.ink, width: 2)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: AppColors.turmericSoft,
      labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    ),
    // Pop-up messages: a rounded soil card floating above the glass bottom bar
    // and the Scan button, not a flat band across the screen.
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.soil,
      elevation: 6,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      contentTextStyle: const TextStyle(
        fontFamily: AppFonts.body,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
      actionTextColor: AppColors.turmeric,
    ),
  );
}
