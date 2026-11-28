import 'package:material_ui/material_ui.dart';

/// Design tokens and themes (spec §6): light, dark and high-contrast variants,
/// large touch targets and readable text for bright sunlight.
///
/// Colours are neutral placeholders until the UI mock-ups are approved.
abstract final class AppTheme {
  static const Color _seed = Color(0xFF1B6B73);

  /// Minimum size of interactive elements; above the 48 dp Material minimum
  /// so the app is usable with cold or wet hands.
  static const double minTouchTarget = 56;

  static ThemeData light() => _build(ColorScheme.fromSeed(seedColor: _seed));

  static ThemeData dark() => _build(
    ColorScheme.fromSeed(seedColor: _seed, brightness: Brightness.dark),
  );

  static ThemeData highContrastLight() =>
      _build(ColorScheme.fromSeed(seedColor: _seed, contrastLevel: 1));

  static ThemeData highContrastDark() => _build(
    ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
      contrastLevel: 1,
    ),
  );

  static ThemeData _build(ColorScheme scheme) {
    const buttonSize = Size(minTouchTarget, minTouchTarget);

    return ThemeData(
      colorScheme: scheme,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      filledButtonTheme: const FilledButtonThemeData(
        style: ButtonStyle(minimumSize: WidgetStatePropertyAll(buttonSize)),
      ),
      outlinedButtonTheme: const OutlinedButtonThemeData(
        style: ButtonStyle(minimumSize: WidgetStatePropertyAll(buttonSize)),
      ),
      textButtonTheme: const TextButtonThemeData(
        style: ButtonStyle(minimumSize: WidgetStatePropertyAll(buttonSize)),
      ),
    );
  }
}
