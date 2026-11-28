import 'package:fishtactix/core/theme/app_colors.dart';
import 'package:fishtactix/core/theme/app_palette.dart';
import 'package:material_ui/material_ui.dart';

/// Themes built from the UI kit palette (spec §6): dark (primary look of the
/// mock-ups), light and two high-contrast variants for bright sunlight.
///
/// Readability rules (WCAG AA, checked by test/core/theme_contrast_test.dart):
///  - text on the cyan primary is dark, as in the mock-ups;
///  - in the light theme the cyan and the status colours are too light to be
///    used as text on white, so text roles use the kit's text colour;
///  - high-contrast themes keep the palette and use pure black / white text.
abstract final class AppTheme {
  /// Minimum size of interactive elements; above the 48 dp Material minimum
  /// so the app is usable with gloves or wet hands.
  static const double minTouchTarget = 56;

  static ThemeData dark() => _build(
    scheme: const ColorScheme(
      brightness: Brightness.dark,
      primary: AppPalette.primary,
      onPrimary: AppPalette.darkBackground,
      secondary: AppPalette.darkSurfaceElevated,
      onSecondary: AppPalette.darkText,
      error: AppPalette.danger,
      onError: AppPalette.darkBackground,
      surface: AppPalette.darkSurface,
      onSurface: AppPalette.darkText,
      onSurfaceVariant: AppPalette.darkMuted,
      surfaceContainerLowest: AppPalette.darkBackground,
      surfaceContainerHighest: AppPalette.darkSurfaceElevated,
      outline: AppPalette.darkMuted,
      outlineVariant: AppPalette.darkSurfaceElevated,
    ),
    background: AppPalette.darkBackground,
    textAction: AppPalette.primary,
    colors: const AppColors(
      success: AppPalette.success,
      warning: AppPalette.warning,
      danger: AppPalette.danger,
      onStatus: AppPalette.darkBackground,
      muted: AppPalette.darkMuted,
    ),
  );

  static ThemeData light() => _build(
    scheme: const ColorScheme(
      brightness: Brightness.light,
      primary: AppPalette.primary,
      onPrimary: AppPalette.lightText,
      secondary: AppPalette.primary,
      onSecondary: AppPalette.lightText,
      error: AppPalette.danger,
      onError: AppPalette.lightText,
      surface: AppPalette.lightSurface,
      onSurface: AppPalette.lightText,
      onSurfaceVariant: AppPalette.lightText,
      surfaceContainerLowest: AppPalette.lightBackground,
      surfaceContainerHighest: AppPalette.lightBorder,
      // Kit greys are too light for borders (WCAG 1.4.11 needs 3:1).
      outline: AppPalette.lightText,
      outlineVariant: AppPalette.lightBorder,
    ),
    background: AppPalette.lightBackground,
    textAction: AppPalette.lightText,
    colors: const AppColors(
      success: AppPalette.success,
      warning: AppPalette.warning,
      danger: AppPalette.danger,
      onStatus: AppPalette.lightText,
      muted: AppPalette.lightText,
    ),
  );

  static ThemeData highContrastDark() => _build(
    scheme: const ColorScheme(
      brightness: Brightness.dark,
      primary: AppPalette.primary,
      onPrimary: AppPalette.black,
      secondary: AppPalette.darkSurfaceElevated,
      onSecondary: AppPalette.white,
      error: AppPalette.danger,
      onError: AppPalette.black,
      surface: AppPalette.darkBackground,
      onSurface: AppPalette.white,
      onSurfaceVariant: AppPalette.white,
      surfaceContainerLowest: AppPalette.black,
      surfaceContainerHighest: AppPalette.darkSurface,
      outline: AppPalette.white,
      outlineVariant: AppPalette.darkMuted,
    ),
    background: AppPalette.black,
    textAction: AppPalette.primary,
    colors: const AppColors(
      success: AppPalette.success,
      warning: AppPalette.warning,
      danger: AppPalette.danger,
      onStatus: AppPalette.black,
      muted: AppPalette.white,
    ),
  );

  static ThemeData highContrastLight() => _build(
    scheme: const ColorScheme(
      brightness: Brightness.light,
      primary: AppPalette.primary,
      onPrimary: AppPalette.black,
      secondary: AppPalette.primary,
      onSecondary: AppPalette.black,
      error: AppPalette.danger,
      onError: AppPalette.black,
      surface: AppPalette.lightBackground,
      onSurface: AppPalette.black,
      onSurfaceVariant: AppPalette.black,
      surfaceContainerLowest: AppPalette.lightBackground,
      surfaceContainerHighest: AppPalette.lightBorder,
      outline: AppPalette.black,
      outlineVariant: AppPalette.lightText,
    ),
    background: AppPalette.lightBackground,
    textAction: AppPalette.black,
    colors: const AppColors(
      success: AppPalette.success,
      warning: AppPalette.warning,
      danger: AppPalette.danger,
      onStatus: AppPalette.black,
      muted: AppPalette.black,
    ),
  );

  static ThemeData _build({
    required ColorScheme scheme,
    required Color background,
    required Color textAction,
    required AppColors colors,
  }) {
    const buttonSize = Size(minTouchTarget, minTouchTarget);

    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      extensions: [colors],
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: scheme.onSurface,
      ),
      filledButtonTheme: const FilledButtonThemeData(
        style: ButtonStyle(minimumSize: WidgetStatePropertyAll(buttonSize)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(buttonSize),
          foregroundColor: WidgetStatePropertyAll(textAction),
          side: WidgetStatePropertyAll(BorderSide(color: scheme.outline)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(buttonSize),
          foregroundColor: WidgetStatePropertyAll(textAction),
        ),
      ),
    );
  }
}
