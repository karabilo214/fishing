import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_camera_pose.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_alignment.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_projected_depth.dart';
import 'package:fishtactix/features/map/data/depth_grid_repository.dart';
import 'package:fishtactix/features/map/domain/depth_area.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

typedef FishingPhotoCalibrationKey = ({
  String owner,
  String photoId,
  String photoSha256,
});

typedef FishingPhotoCalibration = ({
  FishingCameraPose? camera,
  FishingPhotoAlignment? alignment,
});

final StreamProviderFamily<FishingPhotoCalibration?, FishingPhotoCalibrationKey>
fishingPhotoCalibrationProvider = StreamProvider.autoDispose.family((ref, key) {
  if (ref.watch(mediaOwnerContextProvider).ownerId != key.owner) {
    return Stream.value(null);
  }
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.fishingCameraPoses)..where(
        (row) =>
            row.ownerId.equals(key.owner) & row.photoId.equals(key.photoId),
      ))
      .watchSingleOrNull()
      .map((row) {
        if (row == null) return null;
        final data = jsonDecode(row.payload) as Map<String, Object?>;
        if (data['photo_sha256'] != key.photoSha256) return null;
        return switch (data['alignment']) {
          final Map<String, Object?> alignment => (
            camera: null,
            alignment: FishingPhotoAlignment.fromJson(alignment),
          ),
          _ => (camera: FishingCameraPose.fromJson(data), alignment: null),
        };
      });
});

typedef FishingPhotoDepthKey = ({
  FishingPhotoCalibrationKey photo,
  String waterbodyId,
  double aspectRatio,
});

typedef FishingPhotoDepthView = ({
  List<ProjectedFishingDepth> cells,
  bool pending,
  DepthGrid grid,
});

final StreamProviderFamily<FishingPhotoDepthView, FishingPhotoDepthKey>
fishingProjectedDepthsProvider = StreamProvider.autoDispose.family((
  ref,
  key,
) async* {
  final calibration = ref
      .watch(fishingPhotoCalibrationProvider(key.photo))
      .asData
      ?.value;
  final camera = calibration?.camera;
  final alignment = calibration?.alignment;
  final point =
      alignment?.point ??
      (camera == null ? null : GridPoint(camera.latitude, camera.longitude));
  if (point == null) return;
  final repository = ref.watch(depthGridRepositoryProvider);
  final area = DepthArea.around(
    key.waterbodyId,
    point.latitude,
    point.longitude,
  );
  if (area == null) return;
  FishingPhotoDepthView project(DepthGrid grid) => (
    cells: alignment == null
        ? projectFishingDepths(grid, camera!)
        : projectAlignedFishingDepths(grid, alignment, key.aspectRatio),
    pending: grid.isPending,
    grid: grid,
  );
  final saved = await repository.savedArea(area, forCasting: true);
  if (saved != null && ref.mounted) yield project(saved);
  final start = DateTime.now();
  while (ref.mounted) {
    try {
      final updated = await repository.refreshArea(area, forCasting: true);
      if (!ref.mounted || updated == null) return;
      yield project(updated);
      if (!updated.isPending) return;
    } on AppFailure {
      return;
    }
    await Future<void>.delayed(
      DateTime.now().difference(start) < const Duration(minutes: 2)
          ? const Duration(seconds: 15)
          : const Duration(minutes: 1),
    );
  }
});
