import 'package:flutter/material.dart';

class MithuTheme {
  static const blue = Color(0xFF45B5FF);

  static ThemeData get dark => _build(
        brightness: Brightness.dark,
        scaffold: const Color(0xFF07101F),
        surface: const Color(0xFF101C31),
        surfaceLow: const Color(0xFF111E32),
        surfaceHigh: const Color(0xFF19283D),
        primary: blue,
        onSurface: Colors.white,
        primaryContainer: const Color(0xFF12304B),
        onPrimaryContainer: Colors.white,
        outline: const Color(0xFF34465D),
      );

  static ThemeData get light => _build(
        brightness: Brightness.light,
        scaffold: const Color(0xFFF3F6FB),
        surface: Colors.white,
        surfaceLow: const Color(0xFFF8FAFC),
        surfaceHigh: const Color(0xFFE7EDF4),
        primary: const Color(0xFF087FBA),
        onSurface: const Color(0xFF182230),
        primaryContainer: const Color(0xFFD9EEFA),
        onPrimaryContainer: const Color(0xFF08314B),
        outline: const Color(0xFFD0D9E4),
      );

  static ThemeData _build({
    required Brightness brightness,
    required Color scaffold,
    required Color surface,
    required Color surfaceLow,
    required Color surfaceHigh,
    required Color primary,
    required Color onSurface,
    required Color primaryContainer,
    required Color onPrimaryContainer,
    required Color outline,
  }) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: dark ? const Color(0xFF07101F) : Colors.white,
      secondary: dark ? const Color(0xFF75D4FF) : const Color(0xFF087FBA),
      onSecondary: dark ? const Color(0xFF07101F) : Colors.white,
      error: dark ? const Color(0xFFFF7885) : const Color(0xFFB42332),
      onError: Colors.white,
      surface: surface,
      onSurface: onSurface,
      primaryContainer: primaryContainer,
      onPrimaryContainer: onPrimaryContainer,
      secondaryContainer: dark
          ? const Color(0xFF153149)
          : const Color(0xFFE3F3FC),
      onSecondaryContainer: onPrimaryContainer,
      surfaceContainerLowest: surface,
      surfaceContainerLow: surfaceLow,
      surfaceContainer: surface,
      surfaceContainerHigh: surfaceHigh,
      surfaceContainerHighest: surfaceHigh,
      outline: outline,
      outlineVariant: outline.withValues(alpha: .65),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: dark ? Colors.white : const Color(0xFF182230),
      onInverseSurface: dark ? const Color(0xFF182230) : Colors.white,
      inversePrimary: dark ? const Color(0xFF087FBA) : const Color(0xFF75D4FF),
      surfaceTint: primary,
    );

    return ThemeData(
      brightness: brightness,
      scaffoldBackgroundColor: scaffold,
      colorScheme: scheme,
      useMaterial3: true,
      fontFamily: 'Roboto',
      appBarTheme: AppBarTheme(
        backgroundColor: scaffold,
        surfaceTintColor: Colors.transparent,
        foregroundColor: onSurface,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: outline.withValues(alpha: dark ? .28 : .8)),
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: primary.withValues(alpha: .16),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(color: onSurface, fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? Colors.white.withValues(alpha: .045) : surfaceHigh,
        hintStyle: TextStyle(color: onSurface.withValues(alpha: .48)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: primary, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? surfaceHigh : const Color(0xFF202A37),
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
