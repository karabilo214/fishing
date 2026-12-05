import 'dart:math' as math;

import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';

typedef CastingRange = ({double minM, double maxM});
typedef _Patch = ({double west, double east, double south, double north});

class FishingCastingCandidate {
  const new({
    required this.corners,
    required this.frame,
    required this.nearM,
    required this.farM,
    required this.depthMinM,
    required this.depthMaxM,
    required this.depthQuality,
  });

  final List<WaterPoint> corners;
  final List<FramePoint> frame;
  final double nearM;
  final double farM;
  final double depthMinM;
  final double? depthMaxM;
  final int depthQuality;
}

CastingRange? fishingCastingRange(String method) => switch (method) {
  'float' => (minM: 2, maxM: 15),
  'fly' => (minM: 5, maxM: 20),
  'spinning' => (minM: 5, maxM: 40),
  'feeder' => (minM: 15, maxM: 60),
  'carp' => (minM: 20, maxM: 100),
  _ => null,
};

/// Builds fully covered squares from the saved depth grid. Each square is
/// projected at the water surface and rejected if any corner is out of view.
/// A square is a candidate for analysis, regardless of its depth quality.
List<FishingCastingCandidate> fishingCastingCandidates({
  required DepthGrid grid,
  required double latitude,
  required double longitude,
  required CastingRange range,
  required FishingPhotoProjection projection,
  required double cameraHeightM,
}) {
  if (!grid.hasCells ||
      !latitude.isFinite ||
      latitude.abs() >= 90 ||
      !longitude.isFinite ||
      longitude.abs() > 180 ||
      !range.minM.isFinite ||
      !range.maxM.isFinite ||
      range.minM < 0 ||
      range.maxM > 100 ||
      range.minM > range.maxM) {
    return const [];
  }
  // The tangent-plane scale is evaluated at the fisher; casting ranges are
  // limited to 100 metres. Longitude differences wrap at the antimeridian.
  const latitudeScale = math.pi * 6371008.8 / 180;
  final longitudeScale = latitudeScale * math.cos(latitude * math.pi / 180);
  final tiles = [
    for (final tile in grid.tiles)
      if (tile.cellLat > 0 && tile.cellLon > 0)
        (
          tile: tile,
          west:
              ((tile.originLon - longitude + 540) % 360 - 180) * longitudeScale,
          north: (tile.originLat - latitude) * latitudeScale,
          cellWidth: tile.cellLon * longitudeScale,
          cellHeight: tile.cellLat * latitudeScale,
        ),
  ];
  final result = <FishingCastingCandidate>[];
  for (final size in [10.0, 20.0]) {
    final step = size == 10 ? 2.5 : 10.0;
    final count = ((size == 10 ? math.min(20, range.maxM) : range.maxM) / step)
        .ceil();
    final half = size / 2;
    for (var x = -count; x <= count; x++) {
      for (var y = -count; y <= count; y++) {
        final square = (
          west: x * step - half,
          east: x * step + half,
          south: y * step - half,
          north: y * step + half,
        );
        final near = math.sqrt(
          _axisDistance(square.west, square.east) +
              _axisDistance(square.south, square.north),
        );
        final far = math.sqrt(
          math.max(square.west.abs(), square.east.abs()) *
                  math.max(square.west.abs(), square.east.abs()) +
              math.max(square.south.abs(), square.north.abs()) *
                  math.max(square.south.abs(), square.north.abs()),
        );
        if (near < range.minM ||
            far > range.maxM ||
            (far <= 20) != (size == 10)) {
          continue;
        }
        final corners = [
          (eastM: square.west, northM: square.south),
          (eastM: square.east, northM: square.south),
          (eastM: square.east, northM: square.north),
          (eastM: square.west, northM: square.north),
        ];
        final frame = [
          for (final corner in corners)
            if (projection.project(corner, cameraHeightM: cameraHeightM)
                case final pixel?
                when pixel.x >= 0 &&
                    pixel.x <= 1 &&
                    pixel.y >= 0 &&
                    pixel.y <= 1)
              pixel,
        ];
        if (frame.length != corners.length) continue;

        final patches = <_Patch>[];
        var depthMin = double.infinity;
        var depthMax = 0.0;
        var hasLowerBoundOnly = false;
        var quality = 100;
        for (final entry in tiles) {
          final tile = entry.tile;
          final firstCol = math.max(
            0,
            ((square.west - entry.west) / entry.cellWidth).floor(),
          );
          final lastCol = math.min(
            tile.width,
            ((square.east - entry.west) / entry.cellWidth).ceil(),
          );
          final firstRow = math.max(
            0,
            ((entry.north - square.north) / entry.cellHeight).floor(),
          );
          final lastRow = math.min(
            tile.height,
            ((entry.north - square.south) / entry.cellHeight).ceil(),
          );
          for (var row = firstRow; row < lastRow; row++) {
            for (var col = firstCol; col < lastCol; col++) {
              final cell = tile.cell(row, col);
              if (cell == null ||
                  cell.quality < 1 ||
                  cell.quality > 100 ||
                  cell.maxM != null && cell.maxM! < cell.minM) {
                continue;
              }
              final patch = (
                west: math.max(square.west, entry.west + col * entry.cellWidth),
                east: math.min(
                  square.east,
                  entry.west + (col + 1) * entry.cellWidth,
                ),
                south: math.max(
                  square.south,
                  entry.north - (row + 1) * entry.cellHeight,
                ),
                north: math.min(
                  square.north,
                  entry.north - row * entry.cellHeight,
                ),
              );
              if (patch.west >= patch.east || patch.south >= patch.north) {
                continue;
              }
              patches.add(patch);
              depthMin = math.min(depthMin, cell.minM);
              depthMax = math.max(depthMax, cell.maxM ?? 0);
              hasLowerBoundOnly |= cell.deeperThan;
              quality = math.min(quality, cell.quality);
            }
          }
        }
        if (_coversSquare(square, patches)) {
          result.add(
            FishingCastingCandidate(
              corners: corners,
              frame: frame,
              nearM: near,
              farM: far,
              depthMinM: depthMin,
              depthMaxM: hasLowerBoundOnly ? null : depthMax,
              depthQuality: quality,
            ),
          );
        }
      }
    }
  }
  return result;
}

double _axisDistance(double lower, double upper) {
  if (lower <= 0 && upper >= 0) return 0;
  final nearest = math.min(lower.abs(), upper.abs());
  return nearest * nearest;
}

bool _coversSquare(_Patch square, List<_Patch> patches) {
  // Check the vertical coverage on every strip between neighbouring cell
  // edges. Summing areas would count overlapping tiles twice and miss gaps.
  final edges = {
    square.west,
    square.east,
    for (final patch in patches) ...[patch.west, patch.east],
  }.toList()..sort();
  const arithmeticToleranceM = 1e-6;
  for (var i = 0; i + 1 < edges.length; i++) {
    if (edges[i + 1] - edges[i] <= arithmeticToleranceM) continue;
    final center = (edges[i] + edges[i + 1]) / 2;
    final covering =
        patches
            .where((patch) => patch.west <= center && center <= patch.east)
            .toList()
          ..sort((a, b) => a.south.compareTo(b.south));
    var end = square.south;
    for (final patch in covering) {
      if (patch.south > end + arithmeticToleranceM) break;
      end = math.max(end, patch.north);
    }
    if (end < square.north - arithmeticToleranceM) return false;
  }
  return true;
}
