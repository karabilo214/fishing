import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The shape of a waterbody drawn from its light outline: always available,
/// works offline, shown until a picture exists.
class WaterbodySilhouette extends StatelessWidget {
  const new({required this.rings, super.key});

  /// Outer rings as (longitude, latitude).
  final List<List<(double, double)>> rings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: CustomPaint(
        painter: _SilhouettePainter(
          rings,
          fill: scheme.primary.withValues(alpha: 0.35),
          stroke: scheme.primary,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _SilhouettePainter extends CustomPainter {
  new(this.rings, {required this.fill, required this.stroke});

  final List<List<(double, double)>> rings;
  final Color fill;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    if (rings.isEmpty) {
      return;
    }
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = -double.infinity;
    var maxY = -double.infinity;
    final points = [for (final ring in rings) ...ring];
    final lat = points.map((p) => p.$2).reduce((a, b) => a + b) / points.length;
    // Longitude degrees shrink towards the poles.
    final kx = math.cos(lat * math.pi / 180);
    for (final (lon, la) in points) {
      minX = math.min(minX, lon * kx);
      maxX = math.max(maxX, lon * kx);
      minY = math.min(minY, la);
      maxY = math.max(maxY, la);
    }
    final w = math.max(maxX - minX, 1e-9);
    final h = math.max(maxY - minY, 1e-9);
    // Keep the shape's proportions, centred, with a margin.
    final scale = math.min(size.width * 0.7 / w, size.height * 0.7 / h);
    final dx = (size.width - w * scale) / 2;
    final dy = (size.height - h * scale) / 2;
    final path = Path()..fillType = PathFillType.evenOdd;
    for (final ring in rings) {
      for (var i = 0; i < ring.length; i++) {
        final x = dx + (ring[i].$1 * kx - minX) * scale;
        final y = dy + (maxY - ring[i].$2) * scale;
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      path.close();
    }
    canvas
      ..drawPath(path, Paint()..color = fill)
      ..drawPath(
        path,
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_SilhouettePainter old) =>
      old.rings != rings || old.fill != fill || old.stroke != stroke;
}
