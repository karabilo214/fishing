import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_projected_depth.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class FishingPhotoDepthOverlay extends ConsumerWidget {
  const new({required this.cells, this.visibleWater = const [], super.key});
  final List<ProjectedFishingDepth> cells;
  final List<FramePoint> visibleWater;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final format = MeasurementFormatter(
      units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
      l10n: AppLocalizations.of(context),
    );
    return RepaintBoundary(
      child: CustomPaint(
        painter: _DepthPainter(cells, visibleWater, [
          for (final cell in cells)
            if (cell.depth.maxM case final maximum?)
              '${format.length(cell.depth.minM)}–${format.length(maximum)}'
            else
              '> ${format.length(cell.depth.minM)}',
        ]),
      ),
    );
  }
}

class _DepthPainter extends CustomPainter {
  const new(this.cells, this.visibleWater, this.labels);
  final List<FramePoint> visibleWater;
  final List<ProjectedFishingDepth> cells;
  final List<String> labels;

  // Same depth bands as the map, independent of casting priority.
  static Color color(double depth) => switch (depth) {
    < 3 => const Color(0xFFCFE8F3),
    < 10 => const Color(0xFF8CC4E0),
    < 20 => const Color(0xFF3D8FC4),
    < 40 => const Color(0xFF1F5F99),
    _ => const Color(0xFF0B3460),
  };

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    final mask = visibleWater.isEmpty
        ? null
        : (Path()..addPolygon([
            for (final point in visibleWater)
              Offset(point.x * size.width, point.y * size.height),
          ], true));
    if (mask != null) canvas.clipPath(mask);
    for (var i = 0; i < cells.length; i++) {
      final cell = cells[i];
      final points = [
        for (final point in cell.corners)
          Offset(point.x * size.width, point.y * size.height),
      ];
      final shade = color(cell.depth.minM);
      final path = Path()..addPolygon(points, true);
      final edge = Color.lerp(shade, const Color(0xFF0B3460), 0.7)!;
      canvas
        ..drawPath(path, Paint()..color = shade.withValues(alpha: 0.65))
        ..drawPath(
          path,
          Paint()
            ..color = edge.withValues(alpha: 0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.65,
        );
      if (path.getBounds().height < 16) continue;
      final visible = mask == null
          ? path
          : Path.combine(PathOperation.intersect, path, mask);
      final box = visible.getBounds();
      if (box.height < 16) continue;
      final text = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: const TextStyle(
            color: Color(0xFFFFFFFF),
            fontSize: 10,
            shadows: [Shadow(blurRadius: 3)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final center = box.center;
      final label = Rect.fromCenter(
        center: center,
        width: text.width,
        height: text.height,
      );
      if (box.width >= text.width + 8 &&
          (mask == null ||
              (visible.contains(label.topLeft) &&
                  visible.contains(label.topRight) &&
                  visible.contains(label.bottomLeft) &&
                  visible.contains(label.bottomRight)))) {
        text.paint(canvas, label.topLeft);
      }
      text.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DepthPainter oldDelegate) =>
      !listEquals(cells, oldDelegate.cells) ||
      !listEquals(visibleWater, oldDelegate.visibleWater) ||
      !listEquals(labels, oldDelegate.labels);
}
