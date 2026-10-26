import 'package:flutter/material.dart';

abstract final class AppTheme {
  static final ThemeData light = _build(
    ColorScheme.fromSeed(
      seedColor: const Color(0xFF20385B),
      brightness: Brightness.light,
    ).copyWith(
      primary: const Color(0xFF20384F),
      onPrimary: Colors.white,
      surface: const Color(0xFFF7F8FA),
      surfaceContainerLow: Colors.white,
      onSurface: const Color(0xFF192D42),
      onSurfaceVariant: const Color(0xFF5C6F86),
      secondaryContainer: const Color(0xFFE8F0F8),
      onSecondaryContainer: const Color(0xFF20384F),
      outlineVariant: const Color(0xFFD9E2ED),
    ),
  );

  static final ThemeData dark = _build(
    ColorScheme.fromSeed(
      seedColor: const Color(0xFFAFC8F0),
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFFA6C9F5),
      onPrimary: const Color(0xFF142B49),
      surface: const Color(0xFF101820),
      surfaceContainerLow: const Color(0xFF1C2834),
      onSurface: const Color(0xFFEDF1F6),
      onSurfaceVariant: const Color(0xFFB0BECE),
      secondaryContainer: const Color(0xFF283B50),
      onSecondaryContainer: const Color(0xFFE1EAF5),
      outlineVariant: const Color(0xFF3A4B5D),
    ),
  );

  static ThemeData _build(ColorScheme colors) => ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    textTheme: TextTheme(
      headlineMedium: TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
      headlineSmall: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
      titleLarge: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
      titleMedium: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
      bodyLarge: TextStyle(fontSize: 16, color: colors.onSurface),
      bodyMedium: TextStyle(
        fontSize: 14,
        color: colors.onSurfaceVariant,
        height: 1.45,
      ),
      bodySmall: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 52),
        foregroundColor: colors.onSurface,
        side: BorderSide(color: colors.primary),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLow,
      contentPadding: const EdgeInsets.all(18),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLow,
      indicatorColor: colors.secondaryContainer,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(fontSize: 11, color: colors.onSurface),
      ),
    ),
  );
}
