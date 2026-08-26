import 'package:flutter/material.dart';

// Same dark chrome as the Field Notes family; amber accent for a console tool.
const bg = Color(0xFF0B1320);
const surface = Color(0xFF111D2E);
const surface2 = Color(0xFF16273B);
const line = Color(0xFF23364C);
const ink = Color(0xFFEAF1F8);
const mut = Color(0xFF9FB3C8);
const accent = Color(0xFF34D399); // terminal green
const amber = Color(0xFFF59E0B);
const bad = Color(0xFFEF4444);
const ok = Color(0xFF34D399);

ThemeData fieldConsoleTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: bg,
    colorScheme: const ColorScheme.dark(
      primary: accent,
      secondary: amber,
      surface: surface,
      error: bad,
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
    dividerColor: line,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      isDense: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: line),
      ),
      hintStyle: const TextStyle(color: mut),
      labelStyle: const TextStyle(color: mut),
    ),
  );
}
