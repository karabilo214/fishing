import 'dart:typed_data';

import 'package:fishtactix/features/fishing_session/domain/fishing_photo_alignment.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_projected_depth.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_photo_depth_overlay.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class FishingPhotoWaterEditor extends StatefulWidget {
  const new({
    required this.photo,
    required this.aspect,
    required this.alignment,
    required this.depths,
    required this.maxDistanceM,
    super.key,
  });

  final Uint8List photo;
  final double aspect;
  final FishingPhotoAlignment alignment;
  final DepthGrid? depths;
  final double? maxDistanceM;

  @override
  State<FishingPhotoWaterEditor> createState() =>
      _FishingPhotoWaterEditorState();
}

class _FishingPhotoWaterEditorState extends State<FishingPhotoWaterEditor> {
  late List<FramePoint> points = widget.alignment.visibleWater;
  late double heading = widget.alignment.heading;
  late double tilt = widget.alignment.tilt;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final valid = FishingPhotoAlignment.validVisibleWater(points);
    final alignment = widget.alignment.withView(
      heading: heading,
      tilt: tilt,
      visibleWater: valid ? points : const [],
    );
    final depths = widget.depths;
    final maxDistance = widget.maxDistanceM;
    final cells = depths == null
        ? const <ProjectedFishingDepth>[]
        : projectAlignedFishingDepths(depths, alignment, widget.aspect)
              .where(
                (cell) => maxDistance == null || cell.distanceM <= maxDistance,
              )
              .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(l.fishingWaterBoundary),
        actions: [
          IconButton(
            tooltip: l.fishingWaterClear,
            onPressed: points.isEmpty
                ? null
                : () => setState(() => points = []),
            icon: const Icon(Icons.delete_outline),
          ),
          IconButton(
            tooltip: l.fishingWaterUndo,
            onPressed: points.isEmpty
                ? null
                : () => setState(
                    () => points = points.sublist(0, points.length - 1),
                  ),
            icon: const Icon(Icons.undo),
          ),
          TextButton(
            onPressed:
                valid ||
                    points.isEmpty &&
                        (heading != widget.alignment.heading ||
                            tilt != widget.alignment.tilt ||
                            widget.alignment.visibleWater.isNotEmpty)
                ? () => Navigator.of(context).pop(alignment)
                : null,
            child: Text(l.tackleSave),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(l.fishingWaterBoundaryHelp),
            ),
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: widget.aspect,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final size = box.biggest;
                      return GestureDetector(
                        key: const ValueKey('fishing-water-boundary-photo'),
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (event) {
                          if (points.length ==
                              FishingPhotoAlignment.maxWaterVertices) {
                            return;
                          }
                          final point = (
                            x: (event.localPosition.dx / size.width).clamp(
                              0.0,
                              1.0,
                            ),
                            y: (event.localPosition.dy / size.height).clamp(
                              0.0,
                              1.0,
                            ),
                          );
                          if (points.lastOrNull != point) {
                            setState(() => points = [...points, point]);
                          }
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.memory(widget.photo, fit: BoxFit.contain),
                            if (points.isEmpty || valid)
                              FishingPhotoDepthOverlay(
                                cells: cells,
                                visibleWater: alignment.visibleWater,
                              ),
                            CustomPaint(
                              painter: _WaterBoundaryPainter(
                                points,
                                colors.primary,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  Text(l.fishingWaterHeading(heading.toStringAsFixed(0))),
                  Slider(
                    key: const ValueKey('fishing-water-heading'),
                    value: heading,
                    min: 0,
                    max: 360,
                    divisions: 360,
                    semanticFormatterCallback: (value) =>
                        '${value.toStringAsFixed(0)}°',
                    onChanged: (value) => setState(() => heading = value),
                  ),
                  Text('${l.fishingAlignmentTilt} ${tilt.toStringAsFixed(1)}°'),
                  Slider(
                    value: tilt,
                    min: -30,
                    max: 70,
                    divisions: 200,
                    semanticFormatterCallback: (value) =>
                        '${value.toStringAsFixed(1)}°',
                    onChanged: (value) => setState(() => tilt = value),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WaterBoundaryPainter extends CustomPainter {
  const new(this.points, this.color);
  final List<FramePoint> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final offsets = [
      for (final point in points)
        Offset(point.x * size.width, point.y * size.height),
    ];
    final outline = Path()..addPolygon(offsets, points.length >= 3);
    canvas.drawPath(
      outline,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    for (final point in offsets) {
      canvas.drawCircle(point, 5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_WaterBoundaryPainter oldDelegate) =>
      points != oldDelegate.points || color != oldDelegate.color;
}
