import 'dart:async';

import 'package:fishtactix/features/map/domain/offline_area.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

/// Events of one area download.
sealed class AreaDownloadEvent {
  const new();
}

class AreaDownloadProgress extends AreaDownloadEvent {
  const new(this.progress, this.bytes);

  /// 0–100.
  final double progress;
  final int bytes;
}

class AreaDownloadDone extends AreaDownloadEvent {
  const new();
}

class AreaDownloadFailed extends AreaDownloadEvent {
  const new({required this.tooManyTiles});

  /// The map library refused the area as larger than its tile limit.
  final bool tooManyTiles;
}

/// Base map areas stored by the map library on the phone.
abstract interface class OfflineMaps {
  /// Applies the provider's limits to every download.
  Future<void> configure({required int maxTiles, required int maxParallel});

  Future<List<OfflineArea>> list();

  /// Starts a download and returns the area id; progress comes in [onEvent].
  Future<int> download({
    required String styleUrl,
    required String basemapId,
    required GeoBounds bounds,
    required ZoomRange zooms,
    required DateTime createdAt,
    required void Function(AreaDownloadEvent event) onEvent,
  });

  Future<void> delete(int id);
}

class MapLibreOfflineMaps implements OfflineMaps {
  const new();

  static const _basemapKey = 'basemap';
  static const _createdKey = 'created_at';

  @override
  Future<void> configure({
    required int maxTiles,
    required int maxParallel,
  }) async {
    await ml.setOfflineTileCountLimit(maxTiles);
    await ml.setOfflineMaxConcurrentRequests(
      maxRequests: maxParallel,
      maxRequestsPerHost: maxParallel,
    );
  }

  @override
  Future<List<OfflineArea>> list() async {
    final regions = await ml.getListOfRegions();
    return [
      for (final region in regions)
        if (region.metadata[_basemapKey] case final String basemapId)
          await _area(region, basemapId),
    ];
  }

  Future<OfflineArea> _area(ml.OfflineRegion region, String basemapId) async {
    final status = await ml.getOfflineRegionStatus(region.id);
    final b = region.definition.bounds;
    return OfflineArea(
      id: region.id,
      basemapId: basemapId,
      bounds: GeoBounds(
        south: b.southwest.latitude,
        west: b.southwest.longitude,
        north: b.northeast.latitude,
        east: b.northeast.longitude,
      ),
      zooms: ZoomRange(region.definition.minZoom, region.definition.maxZoom),
      createdAt:
          DateTime.tryParse(region.metadata[_createdKey] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      bytes: status.completedResourceSize,
      complete: status.isComplete,
    );
  }

  @override
  Future<int> download({
    required String styleUrl,
    required String basemapId,
    required GeoBounds bounds,
    required ZoomRange zooms,
    required DateTime createdAt,
    required void Function(AreaDownloadEvent event) onEvent,
  }) async {
    final region = await ml.downloadOfflineRegion(
      ml.OfflineRegionDefinition(
        bounds: ml.LatLngBounds(
          southwest: ml.LatLng(bounds.south, bounds.west),
          northeast: ml.LatLng(bounds.north, bounds.east),
        ),
        mapStyleUrl: styleUrl,
        minZoom: zooms.min,
        maxZoom: zooms.max,
      ),
      metadata: {
        _basemapKey: basemapId,
        _createdKey: createdAt.toUtc().toIso8601String(),
      },
      onEvent: (event) => onEvent(switch (event) {
        ml.InProgress(:final progress, :final completedResourceSize) =>
          AreaDownloadProgress(progress, completedResourceSize),
        ml.Success() => const AreaDownloadDone(),
        ml.Error(:final PlatformException cause) => AreaDownloadFailed(
          tooManyTiles: cause.code == 'TILE_COUNT_LIMIT_EXCEEDED',
        ),
        _ => const AreaDownloadFailed(tooManyTiles: false),
      }),
    );
    return region.id;
  }

  @override
  Future<void> delete(int id) => ml.deleteOfflineRegion(id);
}

final offlineMapsProvider = Provider<OfflineMaps>(
  (ref) => const MapLibreOfflineMaps(),
);
