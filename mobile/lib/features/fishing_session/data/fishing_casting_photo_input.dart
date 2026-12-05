import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_camera_pose.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_casting_candidates.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/map/data/depth_grid_repository.dart';
import 'package:fishtactix/features/map/domain/depth_area.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/profile/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

typedef CastingPhotoKey = ({
  String owner,
  String photoId,
  String photoSha256,
  String? waterbodyId,
  String? method,
  String? targetSpecies,
});

final FutureProviderFamily<CastingPhotoInput?, CastingPhotoKey>
fishingCastingPhotoInputProvider = FutureProvider.autoDispose
    .family<CastingPhotoInput?, CastingPhotoKey>((ref, key) async {
      final access = ref.watch(mediaOwnerContextProvider);
      final waterbodyId = key.waterbodyId;
      if (access.ownerId != key.owner || waterbodyId == null) return null;
      final db = ref.watch(appDatabaseProvider);
      final grids = ref.watch(depthGridRepositoryProvider);
      final profiles = ref.watch(profileRepositoryProvider);
      final row =
          await (db.select(db.fishingCameraPoses)..where(
                (pose) =>
                    pose.ownerId.equals(key.owner) &
                    pose.photoId.equals(key.photoId),
              ))
              .getSingleOrNull();
      if (row == null || !ref.mounted) return null;
      final data = jsonDecode(row.payload) as Map<String, Object?>;
      if (data['photo_sha256'] != key.photoSha256) return null;
      final method =
          key.method ??
          (await profiles.watch(key.owner).first)?.fishingMethods.firstOrNull ??
          'spinning';
      final range = fishingCastingRange(method);
      if (range == null || !ref.mounted) return null;
      final pose = FishingCameraPose.fromJson(data);
      final area = DepthArea.around(waterbodyId, pose.latitude, pose.longitude);
      if (area == null) return null;
      var grid = await grids.savedArea(area, forCasting: true);
      if (grid == null && ref.mounted) {
        try {
          grid = await grids.refreshArea(area, forCasting: true);
        } on AppFailure {
          // A photo can still be analyzed for visible observations.
        }
      }
      if (grid == null || !ref.mounted) return null;
      final candidates = fishingCastingCandidates(
        grid: grid,
        latitude: pose.latitude,
        longitude: pose.longitude,
        range: range,
        projection: pose.projection,
        cameraHeightM: FishingPhotoProjection.standingBankHeightM,
      )..sort((a, b) => b.depthQuality.compareTo(a.depthQuality));
      final zones = <(int, int), CastingPhotoZone>{};
      for (final candidate in candidates) {
        final zone = _zone(candidate, pose);
        if (zone == null) continue;
        final points = candidate.frame;
        final centerX = points.map((p) => p.x).reduce((a, b) => a + b) / 4;
        final centerY = points.map((p) => p.y).reduce((a, b) => a + b) / 4;
        zones.putIfAbsent((
          (centerX * 4).floor(),
          (centerY * 4).floor(),
        ), () => zone);
        if (zones.length == CastingPhotoInput.limit) break;
      }
      return zones.isEmpty
          ? null
          : CastingPhotoInput(
              method: method,
              targetSpecies: CastingPhotoInput.validTarget(key.targetSpecies),
              candidates: List.unmodifiable(zones.values),
            );
    });

CastingPhotoZone? _zone(
  FishingCastingCandidate candidate,
  FishingCameraPose pose,
) {
  final width = candidate.corners[1].eastM - candidate.corners[0].eastM;
  final angularDisplacement =
      2 * candidate.farM * math.sin(pose.attitudeErrorRadians / 2);
  if (pose.positionErrorM + angularDisplacement >= width) return null;
  var left = 1.0;
  var top = 1.0;
  var right = 0.0;
  var bottom = 0.0;
  for (final point in candidate.corners) {
    final bounds = pose.projection.bounds(
      point,
      cameraHeightM: FishingPhotoProjection.standingBankHeightM,
      positionErrorM: pose.positionErrorM,
      attitudeErrorRadians: pose.attitudeErrorRadians,
    );
    if (bounds == null) return null;
    left = math.min(left, bounds.left);
    top = math.min(top, bounds.top);
    right = math.max(right, bounds.right);
    bottom = math.max(bottom, bounds.bottom);
  }
  // If even the error envelope cannot stay in view, keep the map fallback.
  if (left < 0 || top < 0 || right > 1 || bottom > 1) return null;
  return CastingPhotoZone(
    polygon: [
      (x: left, y: top),
      (x: right, y: top),
      (x: right, y: bottom),
      (x: left, y: bottom),
    ],
    distanceMinM: math.max(0, candidate.nearM - pose.positionErrorM),
    distanceMaxM: math.min(200, candidate.farM + pose.positionErrorM),
    depthMinM: candidate.depthMinM,
    depthMaxM: candidate.depthMaxM,
    quality: candidate.depthQuality,
  );
}
