import 'dart:math' as math;

import 'package:fishtactix/features/fishing_session/domain/fishing_camera_pose.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_alignment.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';

typedef ProjectedFishingDepth = ({
  List<FramePoint> corners,
  DepthCell depth,
  double distanceM,
});

/// Projects original depth cells, retaining gaps and the source depth ranges.
List<ProjectedFishingDepth> projectFishingDepths(
  DepthGrid grid,
  FishingCameraPose pose,
) => _projectDepths(
  grid,
  latitude: pose.latitude,
  longitude: pose.longitude,
  projection: pose.projection,
  heightM: pose.cameraHeightM,
  radius: 100,
  uncertainty: (
    positionM: pose.positionErrorM,
    attitude: pose.attitudeErrorRadians,
  ),
);

List<ProjectedFishingDepth> projectAlignedFishingDepths(
  DepthGrid grid,
  FishingPhotoAlignment alignment,
  double aspectRatio,
) => _projectDepths(
  grid,
  latitude: alignment.point.latitude,
  longitude: alignment.point.longitude,
  projection: alignment.projection(aspectRatio),
  heightM: alignment.height,
  radius: 500,
);

List<ProjectedFishingDepth> _projectDepths(
  DepthGrid grid, {
  required double latitude,
  required double longitude,
  required FishingPhotoProjection projection,
  required double heightM,
  required double radius,
  ({double positionM, double attitude})? uncertainty,
}) {
  const latitudeScale = math.pi * 6371008.8 / 180;
  final longitudeScale = latitudeScale * math.cos(latitude * math.pi / 180);
  final result = <ProjectedFishingDepth>[];
  for (final tile in grid.tiles) {
    final width = tile.cellLon * longitudeScale;
    final height = tile.cellLat * latitudeScale;
    final resolution = math.min(width, height);
    if (resolution <= (uncertainty?.positionM ?? 0)) continue;
    final west =
        ((tile.originLon - longitude + 540) % 360 - 180) * longitudeScale;
    final north = (tile.originLat - latitude) * latitudeScale;
    final firstCol = math.max(0, ((-radius - west) / width).floor());
    final lastCol = math.min(tile.width, ((radius - west) / width).ceil());
    final firstRow = math.max(0, ((north - radius) / height).floor());
    final lastRow = math.min(tile.height, ((north + radius) / height).ceil());
    for (var row = firstRow; row < lastRow; row++) {
      for (var col = firstCol; col < lastCol; col++) {
        final depth = tile.cell(row, col);
        if (depth == null ||
            depth.quality <= 0 ||
            (depth.maxM != null && depth.maxM! < depth.minM)) {
          continue;
        }
        final left = west + col * width;
        final top = north - row * height;
        final points = [
          (eastM: left, northM: top),
          (eastM: left + width, northM: top),
          (eastM: left + width, northM: top - height),
          (eastM: left, northM: top - height),
        ];
        final distance = points
            .map(
              (point) => math.sqrt(
                point.eastM * point.eastM + point.northM * point.northM,
              ),
            )
            .reduce(math.max);
        if (distance > radius ||
            uncertainty != null &&
                uncertainty.positionM +
                        2 * distance * math.sin(uncertainty.attitude / 2) >=
                    resolution) {
          continue;
        }
        final corners = [
          for (final point in points)
            if (projection.project(point, cameraHeightM: heightM)
                case final projected?
                when projected.x.isFinite && projected.y.isFinite)
              projected,
        ];
        if (corners.length != 4 ||
            corners.every((point) => point.x < 0) ||
            corners.every((point) => point.x > 1) ||
            corners.every((point) => point.y < 0) ||
            corners.every((point) => point.y > 1)) {
          continue;
        }
        final centerEast = left + width / 2;
        final centerNorth = top - height / 2;
        result.add((
          corners: corners,
          depth: depth,
          distanceM: math.sqrt(
            centerEast * centerEast + centerNorth * centerNorth,
          ),
        ));
      }
    }
  }
  return result;
}
