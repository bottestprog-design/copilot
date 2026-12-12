import 'package:flutter/material.dart';

/// Exact design tokens recovered from RafiqStrength GDD v0.7.
abstract final class RafiqColors {
  static const bg = Color(0xFFEEF3FB);
  static const ink = Color(0xFF17243B);
  static const muted = Color(0xFF64718A);
  static const line = Color(0xFFD9E3F0);
  static const blue = Color(0xFF246FDA);
  static const navy = Color(0xFF12233D);
  static const white = Colors.white;
}

ThemeData buildRafiqTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: RafiqColors.blue,
    brightness: Brightness.light,
    primary: RafiqColors.blue,
    surface: RafiqColors.white,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: RafiqColors.bg,
    fontFamily: 'Tahoma',
    dividerColor: RafiqColors.line,
    cardTheme: CardThemeData(
      color: RafiqColors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: RafiqColors.line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: RafiqColors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: RafiqColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: RafiqColors.line),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
    ),
  );
}
