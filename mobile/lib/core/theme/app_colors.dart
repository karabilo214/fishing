import 'package:material_ui/material_ui.dart';

/// Semantic colours that Material's [ColorScheme] has no slot for.
///
/// Statuses (forecast index, warnings, legality) are always shown as a fill or
/// indicator with [onStatus] text on top, and never by colour alone: spec §11
/// requires text and outlines in addition to green / yellow / red.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const new({
    required this.success,
    required this.warning,
    required this.danger,
    required this.onStatus,
    required this.muted,
  });

  final Color success;
  final Color warning;
  final Color danger;

  /// Text and icon colour on top of [success], [warning] and [danger] fills.
  final Color onStatus;

  /// Secondary text (captions, hints). Readable on the theme's surfaces.
  final Color muted;

  @override
  AppColors copyWith({
    Color? success,
    Color? warning,
    Color? danger,
    Color? onStatus,
    Color? muted,
  }) => AppColors(
    success: success ?? this.success,
    warning: warning ?? this.warning,
    danger: danger ?? this.danger,
    onStatus: onStatus ?? this.onStatus,
    muted: muted ?? this.muted,
  );

  @override
  AppColors lerp(covariant AppColors? other, double t) {
    if (other == null) {
      return this;
    }

    return AppColors(
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      onStatus: Color.lerp(onStatus, other.onStatus, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
    );
  }
}

extension AppColorsContext on BuildContext {
  AppColors get appColors => Theme.of(this).extension<AppColors>()!;
}
