import 'package:fishtactix/core/theme/app_colors.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// WCAG 2.x contrast ratio.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final (light, dark) = la > lb ? (la, lb) : (lb, la);

  return (light + 0.05) / (dark + 0.05);
}

void main() {
  final themes = <String, ThemeData>{
    'dark': AppTheme.dark(),
    'light': AppTheme.light(),
    'high-contrast dark': AppTheme.highContrastDark(),
    'high-contrast light': AppTheme.highContrastLight(),
  };

  for (final MapEntry(key: name, value: theme) in themes.entries) {
    group('$name theme meets WCAG AA for text', () {
      final scheme = theme.colorScheme;
      final colors = theme.extension<AppColors>()!;
      final textAction = theme.textButtonTheme.style!.foregroundColor!.resolve(
        <WidgetState>{},
      )!;
      final outlinedAction = theme.outlinedButtonTheme.style!.foregroundColor!
          .resolve(<WidgetState>{})!;
      final minimum = name.startsWith('high-contrast') ? 7.0 : 4.5;

      final pairs = <String, (Color, Color)>{
        'text on background': (scheme.onSurface, theme.scaffoldBackgroundColor),
        'text on surface': (scheme.onSurface, scheme.surface),
        'secondary text on surface': (scheme.onSurfaceVariant, scheme.surface),
        'muted text on surface': (colors.muted, scheme.surface),
        'text buttons on background': (
          textAction,
          theme.scaffoldBackgroundColor,
        ),
        'outlined buttons on background': (
          outlinedAction,
          theme.scaffoldBackgroundColor,
        ),
        'text on primary': (scheme.onPrimary, scheme.primary),
        'text on success': (colors.onStatus, colors.success),
        'text on warning': (colors.onStatus, colors.warning),
      };

      for (final MapEntry(key: label, value: (fg, bg)) in pairs.entries) {
        test(label, () {
          expect(_contrast(fg, bg), greaterThanOrEqualTo(minimum));
        });
      }

      // WCAG 1.4.11: borders of interactive elements need 3:1.
      test('borders of buttons and fields', () {
        expect(
          _contrast(scheme.outline, theme.scaffoldBackgroundColor),
          greaterThanOrEqualTo(3),
        );
      });

      // Red is darker: text on it meets the large-text / UI threshold (3:1).
      test('text on danger', () {
        expect(
          _contrast(colors.onStatus, colors.danger),
          greaterThanOrEqualTo(3),
        );
      });
    });
  }
}
