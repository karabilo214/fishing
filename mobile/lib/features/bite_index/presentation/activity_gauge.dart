import 'package:fishtactix/core/theme/app_colors.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Activity on the approved UI kit's circular scale, without outcome promises.
class ActivityGauge extends StatelessWidget {
  const new({
    required this.index,
    this.size = 148,
    this.color,
    this.fontSize,
    this.textShadows,
    this.showPercent = true,
    this.continuousColor = false,
    super.key,
  });
  final double? index;
  final double size;
  final Color? color;
  final double? fontSize;
  final List<Shadow>? textShadows;
  final bool showPercent;
  final bool continuousColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = index;
    final palette = theme.extension<AppColors>();
    final accent = continuousColor
        ? value == null
              ? theme.colorScheme.outline
              : Color.lerp(
                  palette?.danger ?? theme.colorScheme.error,
                  palette?.success ?? theme.colorScheme.primary,
                  (value / 100).clamp(0.0, 1.0),
                )!
        : (value ?? 0).round() > 50
        ? (theme.extension<AppColors>()?.success ?? theme.colorScheme.primary)
        : theme.colorScheme.primary;
    final text = value == null
        ? '—'
        : !showPercent
        ? NumberFormat.decimalPattern(
            Localizations.localeOf(context).toLanguageTag(),
          ).format(value.round())
        : NumberFormat.percentPattern(
            Localizations.localeOf(context).toLanguageTag(),
          ).format(value.round() / 100);
    final stroke = size < 48
        ? 5 * size / 48
        : size < 100
        ? 5.0
        : 7.0;
    final number = Text(
      text,
      style: theme.textTheme.headlineLarge?.copyWith(
        color: color ?? theme.colorScheme.onSurface,
        shadows: textShadows,
        fontWeight: FontWeight.w700,
        fontSize: fontSize ?? size * .28,
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: value == null ? 0 : value / 100,
              strokeWidth: stroke,
              strokeCap: StrokeCap.round,
              color: accent,
              backgroundColor:
                  color?.withValues(alpha: 0.2) ??
                  theme.colorScheme.outlineVariant,
            ),
          ),
          if (fontSize == null)
            number
          else
            Padding(
              padding: EdgeInsets.all(stroke + 2),
              child: FittedBox(fit: BoxFit.scaleDown, child: number),
            ),
        ],
      ),
    );
  }
}
