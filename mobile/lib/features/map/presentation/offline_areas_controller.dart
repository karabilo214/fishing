import 'dart:async';

import 'package:fishtactix/features/map/data/offline_maps.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/domain/offline_area.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Why an area was not saved.
enum OfflineAreaError {
  /// More tiles than the base map provider allows in one download.
  tooManyTiles,

  /// Larger than the provider allows in one download.
  tooManyBytes,

  /// The download stopped (usually the network).
  failed,
}

class OfflineAreasState {
  const new({
    this.areas = const [],
    this.progress,
    this.downloadedBytes = 0,
    this.error,
  });

  /// Saved areas of the current base map, newest first.
  final List<OfflineArea> areas;

  /// 0–100 while a download runs.
  final double? progress;
  final int downloadedBytes;
  final OfflineAreaError? error;

  bool get downloading => progress != null;
}

/// Saving base map areas for use without a network, within the limits the
/// provider registry gives for the base map (ADR-0016).
class OfflineAreasController extends Notifier<OfflineAreasState> {
  /// Used when the provider sets no limit: MapLibre's own default.
  static const defaultMaxTiles = 6000;
  static const defaultMaxParallel = 4;

  @override
  OfflineAreasState build() => const OfflineAreasState();

  OfflineMaps get _maps => ref.read(offlineMapsProvider);

  Future<void> load(Basemap basemap) async {
    final all = await _maps.list();
    state = OfflineAreasState(
      areas: _of(basemap, all),
      progress: state.progress,
      downloadedBytes: state.downloadedBytes,
    );
  }

  /// Whether [bounds] at [currentZoom] fits the provider's tile limit.
  static bool fits(Basemap basemap, GeoBounds bounds, double currentZoom) =>
      tileCount(bounds, ZoomRange.around(currentZoom)) <=
      (basemap.offlineMaxTiles ?? defaultMaxTiles);

  /// Downloads the visible area. Refused before any request when it needs
  /// more tiles than allowed; stopped and removed when it grows larger than
  /// the byte limit.
  Future<void> save(
    Basemap basemap,
    GeoBounds bounds,
    double currentZoom,
  ) async {
    if (state.downloading) {
      return;
    }
    if (!fits(basemap, bounds, currentZoom)) {
      state = OfflineAreasState(
        areas: state.areas,
        error: OfflineAreaError.tooManyTiles,
      );
      return;
    }
    state = OfflineAreasState(areas: state.areas, progress: 0);
    final done = Completer<OfflineAreaError?>();
    int? id;
    var stopped = false;
    try {
      await _maps.configure(
        maxTiles: basemap.offlineMaxTiles ?? defaultMaxTiles,
        maxParallel: basemap.offlineMaxParallel ?? defaultMaxParallel,
      );
      id = await _maps.download(
        styleUrl: basemap.styleUrl,
        basemapId: basemap.id,
        bounds: bounds,
        zooms: ZoomRange.around(currentZoom),
        createdAt: DateTime.now(),
        onEvent: (event) {
          if (done.isCompleted || stopped) {
            return;
          }
          switch (event) {
            case AreaDownloadProgress(:final progress, :final bytes):
              final maxBytes = basemap.offlineMaxBytes;
              if (maxBytes != null && bytes > maxBytes) {
                stopped = true;
                done.complete(OfflineAreaError.tooManyBytes);
                return;
              }
              state = OfflineAreasState(
                areas: state.areas,
                progress: progress,
                downloadedBytes: bytes,
              );
            case AreaDownloadDone():
              done.complete(null);
            case AreaDownloadFailed(:final tooManyTiles):
              done.complete(
                tooManyTiles
                    ? OfflineAreaError.tooManyTiles
                    : OfflineAreaError.failed,
              );
          }
        },
      );
    } on PlatformException {
      if (!done.isCompleted) {
        done.complete(OfflineAreaError.failed);
      }
    }
    final error = await done.future;
    if (error != null && id != null) {
      // A partial area is not usable offline: do not keep it.
      await _maps.delete(id);
    }
    final all = await _maps.list();
    state = OfflineAreasState(areas: _of(basemap, all), error: error);
  }

  Future<void> delete(Basemap basemap, int id) async {
    await _maps.delete(id);
    await load(basemap);
  }

  static List<OfflineArea> _of(Basemap basemap, List<OfflineArea> all) => [
    for (final a in all)
      if (a.basemapId == basemap.id) a,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
}

final offlineAreasControllerProvider =
    NotifierProvider<OfflineAreasController, OfflineAreasState>(
      OfflineAreasController.new,
    );
