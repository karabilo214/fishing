import 'dart:math' as math;

import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_foreground_positions.dart';
import 'package:fishtactix/features/map/data/depth_grid_repository.dart';
import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/domain/depth_area.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/photo_analysis/domain/photo_analysis.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

/// The precise fix stays on the device. Only public tile keys are requested.
final StreamProvider<GridPoint?>
fishingLivePointProvider = StreamProvider.autoDispose<GridPoint?>((ref) async* {
  final positions = ref.watch(fishingForegroundPositionsProvider);
  var last = Duration.zero;
  try {
    await for (final fix in positions.watch()) {
      if (!ref.mounted) return;
      final age = DateTime.now().toUtc().difference(fix.observedAt);
      if (!fix.valid || age.isNegative || age > const Duration(seconds: 60)) {
        continue;
      }
      final time = Duration(
        milliseconds: fix.observedAt.millisecondsSinceEpoch,
      );
      if (time - last < const Duration(seconds: 15)) continue;
      last = time;
      yield fix.accuracyM <= 100
          ? GridPoint(fix.latitude, fix.longitude)
          : GridPoint.rounded(fix.latitude, fix.longitude);
    }
  } on Object {
    // A disabled or revoked permission leaves the saved/selected point usable.
    yield null;
  }
});

final StreamProviderFamily<WaterbodyFacts?, GridPoint>
fishingLocatedWaterbodyProvider = StreamProvider.autoDispose
    .family<WaterbodyFacts?, GridPoint>((ref, point) async* {
      final maps = ref.watch(mapRepositoryProvider);
      final cached = await maps.savedAt(point.latitude, point.longitude);
      if (cached != null || !ref.mounted) {
        yield cached;
        return;
      }
      try {
        // Discovery uses the same coarse position as weather. The precise fix
        // is used only to clip and summarize the depth tiles on device.
        final coarse = GridPoint.rounded(point.latitude, point.longitude);
        yield await maps.discoverAt(point, coarse);
      } on AppFailure {
        yield null;
      }
    });

typedef FishingDepthKey = ({String waterbodyId, GridPoint point});

// The family type describes the public waterbody and private local point.
// ignore: specify_nonobvious_property_types
final fishingDepthBandsProvider = StreamProvider.autoDispose
    .family<List<PhotoDepthBand>, FishingDepthKey>((ref, key) async* {
      final repository = ref.watch(depthGridRepositoryProvider);
      final area = DepthArea.around(
        key.waterbodyId,
        key.point.latitude,
        key.point.longitude,
      );
      if (area == null) return;
      final saved = await repository.savedArea(area, forCasting: true);
      if (saved != null && ref.mounted) {
        yield summarizeFishingDepths(saved.tiles, area);
      }
      final start = DateTime.now();
      while (ref.mounted) {
        try {
          final fresh = await repository.refreshArea(area, forCasting: true);
          if (!ref.mounted || fresh == null) return;
          yield summarizeFishingDepths(fresh.tiles, area);
          if (!fresh.isPending) return;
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

List<PhotoDepthBand> summarizeFishingDepths(
  Iterable<DepthGridTile> tiles,
  DepthArea area,
) {
  const borders = [20, 40, 100, 500];
  final counts = List.filled(borders.length, 0);
  final lowerBounds = List.filled(borders.length, double.infinity);
  final upperBounds = List<double>.filled(borders.length, 0);
  final openBounds = List.filled(borders.length, false);
  const metresPerDegree = math.pi * 6371008.8 / 180;
  final longitudeScale =
      metresPerDegree * math.cos(area.latitude * math.pi / 180);
  for (final tile in tiles) {
    for (var row = 0; row < tile.height; row++) {
      final north =
          (tile.originLat - (row + .5) * tile.cellLat - area.latitude) *
          metresPerDegree;
      for (var col = 0; col < tile.width; col++) {
        final cell = tile.cell(row, col);
        if (cell == null || cell.quality <= 0) continue;
        final difference =
            (tile.originLon +
                    (col + .5) * tile.cellLon -
                    area.longitude +
                    540) %
                360 -
            180;
        final east = difference * longitudeScale;
        final distance = math.sqrt(north * north + east * east);
        final band = borders.indexWhere((limit) => distance <= limit);
        if (band < 0) continue;
        counts[band]++;
        lowerBounds[band] = math.min(lowerBounds[band], cell.minM);
        upperBounds[band] = math.max(upperBounds[band], cell.maxM ?? cell.minM);
        openBounds[band] |= cell.maxM == null;
      }
    }
  }
  return [
    for (var i = 0; i < borders.length; i++)
      if (counts[i] > 0)
        PhotoDepthBand(
          fromM: i == 0 ? 0 : borders[i - 1],
          toM: borders[i],
          minM: lowerBounds[i],
          maxM: openBounds[i] ? null : upperBounds[i],
          cells: counts[i],
        ),
  ];
}
