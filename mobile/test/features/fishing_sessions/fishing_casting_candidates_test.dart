import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fishtactix/features/fishing_session/domain/fishing_camera_pose.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_casting_candidates.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_projected_depth.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const degreeM = math.pi * 6371008.8 / 180;
  final projection = FishingPhotoProjection(
    right: (east: 1, north: 0, up: 0),
    up: (east: 0, north: 0, up: 1),
    forward: (east: 0, north: 1, up: 0),
    focalX: 0.24,
    focalY: 0.5,
    center: (x: 0.5, y: 0.5),
  );

  DepthGridTile tile(
    double westM,
    double widthM, {
    double southM = 2.5,
    double northM = 12.5,
    int lowerCm = 125,
    int upperCm = 220,
    int quality = 52,
  }) => DepthGridTile(
    originLon: westM / degreeM,
    originLat: northM / degreeM,
    cellLon: widthM / degreeM,
    cellLat: (northM - southM) / degreeM,
    width: 1,
    height: 1,
    minCm: Uint16List.fromList([lowerCm]),
    maxCm: Uint16List.fromList([upperCm]),
    quality: Uint8List.fromList([quality]),
  );

  List<FishingCastingCandidate> candidates(List<DepthGridTile> tiles) =>
      fishingCastingCandidates(
        grid: DepthGrid(
          waterbodyId: 'lake',
          status: DepthGrid.available,
          tiles: tiles,
        ),
        latitude: 0,
        longitude: 0,
        range: fishingCastingRange('float')!,
        projection: projection,
        cameraHeightM: FishingPhotoProjection.standingBankHeightM,
      );

  test('projects covered bathymetry only with a usable position and view', () {
    final grid = DepthGrid(
      waterbodyId: 'lake',
      status: DepthGrid.available,
      tiles: [
        tile(-5, 5, upperCm: DepthGrid.deeperThanCode),
        tile(0, 5, lowerCm: DepthGrid.noData),
        tile(-5, 5, southM: -16, northM: -6),
      ],
    );
    FishingCameraPose pose(double error) => FishingCameraPose.fromJson({
      'exposure_ms': 0,
      'latitude': 0.0,
      'longitude': 0.0,
      'position_error_m': error,
      'attitude_error_rad': 0.0,
      'right': [1, 0, 0],
      'up': [0, 0, 1],
      'forward': [0, 1, 0],
      'focal_x': 0.24,
      'focal_y': 0.5,
      'center_x': 0.5,
      'center_y': 0.5,
    });
    final cells = projectFishingDepths(grid, pose(0.1));
    expect(cells, hasLength(1));
    expect(cells.single.depth.minM, 1.25);
    expect(cells.single.depth.maxM, isNull);
    expect(cells.single.corners, hasLength(4));
    expect(projectFishingDepths(grid, pose(5)), isEmpty);
  });

  test(
    'a 10 metre float square combines the covered patches across a tile seam',
    () {
      final result = candidates([
        tile(-5, 5, lowerCm: 90),
        tile(0, 5, upperCm: 310, quality: 40),
      ]);
      expect(result, hasLength(1));
      final zone = result.single;
      expect(zone.depthMinM, 0.9);
      expect(zone.depthMaxM, 3.1);
      expect(zone.depthQuality, 40);
      expect(zone.partialDepthCoverage, isFalse);
      expect(zone.frame, hasLength(4));
      expect(zone.corners.first, (eastM: -5.0, northM: 2.5));
    },
  );

  test('overlapping cell coverage cannot make up for a missing strip', () {
    expect(
      candidates([tile(-5, 6), tile(-3, 6)]).single.partialDepthCoverage,
      isTrue,
    );
    final zone = candidates([
      tile(-5, 5),
      tile(0, 5, lowerCm: DepthGrid.noData, upperCm: 900),
    ]).single;
    expect(zone.partialDepthCoverage, isTrue);
    expect(zone.depthMaxM, 2.2);
    expect(candidates([tile(-5, 5, lowerCm: DepthGrid.noData)]), isEmpty);
  });

  test('depth alternatives survive in the same part of the frame', () {
    FishingCastingCandidate sample(double depth, int quality) =>
        FishingCastingCandidate(
          corners: const [],
          frame: const [
            (x: .4, y: .4),
            (x: .6, y: .4),
            (x: .6, y: .6),
            (x: .4, y: .6),
          ],
          nearM: 10,
          farM: 20,
          depthMinM: depth,
          depthMaxM: depth + 1,
          depthQuality: quality,
          partialDepthCoverage: quality == 25,
        );
    final shallow = sample(1, 100);
    final deep = sample(8, 25);
    expect(
      shortlistFishingCastingCandidates(
        [shallow, sample(1.1, 99), sample(.9, 98), deep],
        range: fishingCastingRange('spinning')!,
        limit: 2,
      ),
      [shallow, deep],
    );
  });

  test(
    'an open upper depth stays open and points behind the camera are skipped',
    () {
      final result = candidates([
        tile(-5, 5),
        tile(0, 5, upperCm: DepthGrid.deeperThanCode),
        tile(-5, 10, southM: -12.5, northM: -2.5),
      ]);
      expect(result, hasLength(1));
      expect(result.single.depthMaxM, isNull);
      expect(fishingCastingRange('trolling'), isNull);
    },
  );
}
