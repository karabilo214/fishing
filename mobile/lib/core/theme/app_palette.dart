import 'package:material_ui/material_ui.dart';

/// Colour palette from the approved UI kit v3
/// (docs/Fishing_Assistant_UI_Kit_v3/tokens/colors.json, approved 28.11.2026).
///
/// Only these constants may be used for colours; screens read them through
/// [ColorScheme] and AppColors, never directly.
abstract final class AppPalette {
  // Dark theme (primary look of the mock-ups).
  static const darkBackground = Color(0xFF0B1F2A);
  static const darkSurface = Color(0xFF0F2E3A);
  static const darkSurfaceElevated = Color(0xFF156D7A);
  static const darkMuted = Color(0xFF94A3B8);
  static const darkText = Color(0xFFE2E8F0);

  // Light theme.
  static const lightBackground = Color(0xFFFFFFFF);
  static const lightSurface = Color(0xFFF8FAFC);
  static const lightBorder = Color(0xFFE2E8F0);
  static const lightMuted = Color(0xFFCBD5E1);
  static const lightText = Color(0xFF1E293B);

  // Shared accents and statuses.
  static const primary = Color(0xFF22B3C6);
  static const success = Color(0xFF3FD38C);
  static const warning = Color(0xFFF59E0B);
  static const danger = Color(0xFFEF4444);

  // Maximum-contrast text for the high-contrast themes (spec §6).
  static const black = Color(0xFF000000);
  static const white = Color(0xFFFFFFFF);
}
