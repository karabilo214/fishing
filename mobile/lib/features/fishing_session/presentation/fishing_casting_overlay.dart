import 'dart:math' as math;

import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class FishingCastingOverlay extends ConsumerWidget {
  const new({required this.zone, super.key});
  final CastingPhotoZone zone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final format = MeasurementFormatter(
      units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
      l10n: l10n,
    );
    final range =
        '${format.length(zone.distanceMinM, fractionDigits: 0)}'
        '–${format.length(zone.distanceMaxM, fractionDigits: 0)}';
    final shallow = format.length(zone.depthMinM);
    final deep = zone.depthMaxM;
    final depth = deep == null
        ? '> $shallow'
        : '$shallow–${format.length(deep)}';
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(
          painter: _CastingZonePainter(zone, theme.colorScheme.primary),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  zone.partialDepthCoverage
                      ? l10n.fishingCastingPartialEstimate(range, depth)
                      : l10n.fishingCastingEstimate(range, depth),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CastingZonePainter extends CustomPainter {
  const new(this.zone, this.color);
  final CastingPhotoZone zone;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final points = [
      for (final point in zone.polygon)
        Offset(point.x * size.width, point.y * size.height),
    ];
    final path = Path()..addPolygon(points, true);
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.24));
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    canvas
      ..drawPath(path, border..color = const Color(0xFF000000))
      ..drawPath(
        path,
        border
          ..color = color
          ..strokeWidth = 2,
      );
    final center = points.reduce((a, b) => a + b) / points.length.toDouble();
    final start = Offset(size.width / 2, size.height - 4);
    final delta = center - start;
    if (delta.distance <= 16) return;
    final direction = delta / delta.distance;
    final end = center - direction * math.min(10, delta.distance / 3);
    final arrow = Path()
      ..moveTo(start.dx, start.dy)
      ..lineTo(end.dx, end.dy)
      ..moveTo(
        end.dx - 12 * direction.dx + 5 * direction.dy,
        end.dy - 12 * direction.dy - 5 * direction.dx,
      )
      ..lineTo(end.dx, end.dy)
      ..lineTo(
        end.dx - 12 * direction.dx - 5 * direction.dy,
        end.dy - 12 * direction.dy + 5 * direction.dx,
      );
    canvas
      ..drawPath(
        arrow,
        border
          ..color = const Color(0xFF000000)
          ..strokeWidth = 4,
      )
      ..drawPath(
        arrow,
        border
          ..color = color
          ..strokeWidth = 2,
      );
  }

  @override
  bool shouldRepaint(_CastingZonePainter oldDelegate) =>
      zone != oldDelegate.zone || color != oldDelegate.color;
}
