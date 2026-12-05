import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/map/domain/depth_area.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';
import 'package:fishtactix/features/relief/domain/relief_map_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

typedef _SavedTile = ({DepthGrid grid, bool modelled});
typedef _TileResult = ({
  String key,
  String status,
  bool modelled,
  Map<String, Object?>? grid,
  DepthGrid? decoded,
});
typedef _AreaResult = ({
  List<_TileResult> tiles,
  bool fusedEnabled,
  bool modelEnabled,
});

/// Keeps fused depth grids on the phone so the map and casting-square choice
/// work at the water without a network (Offline First, ADR-0062).
///
/// Grids are binary-heavy and per waterbody, so they live as files next to
/// the database rather than in it; at most [savedLimit] are kept, the least
/// recently used are dropped first.
///
/// Grids are computed on demand on the server: a `not_computed` answer queues
/// the waterbody once per app session (this object lives for the session) and
/// the caller sees `pending`. Only `available` grids are saved, so a saved
/// grid is never replaced by a pending or not-yet-computed answer.
class DepthGridRepository {
  new(
    this._api, {
    Future<Directory> Function()? directory,
    this.cacheBytes = 32 * 1024 * 1024,
  }) : _directory = directory ?? _defaultDirectory;

  final ApiClient _api;
  final Future<Directory> Function() _directory;

  static const savedLimit = 50;
  static const _spatialLimit = 256;
  final int cacheBytes;
  final _areaRequests = <String, Future<_AreaResult>>{};
  Future<void> _cacheWrite = Future.value();

  /// Waterbodies queued during this app session; asked at most once each.
  final Set<String> _requested = {};
  final Set<String> _reliefQueued = {};

  static Future<Directory> _defaultDirectory() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/depth-grids');

  static final _safeId = RegExp(r'^[0-9a-f-]{36}$');

  Future<File?> _file(String waterbodyId) async {
    if (!_safeId.hasMatch(waterbodyId)) {
      return null;
    }
    final dir = await _directory();
    return File('${dir.path}/$waterbodyId.json');
  }

  File _tileFile(Directory dir, String waterbody, String key) =>
      File('${dir.path}/${waterbody}_$key.json');

  Future<_SavedTile?> _readTile(File file, String waterbody) async {
    try {
      if (!file.existsSync()) return null;
      final stored =
          jsonDecode(await file.readAsString()) as Map<String, Object?>;
      final grid = DepthGrid.fromJson(stored['grid']! as Map<String, Object?>);
      if (grid.waterbodyId != waterbody || !grid.hasCells) return null;
      unawaited(
        file
            .setLastModified(DateTime.now())
            .onError<FileSystemException>((_, _) {}),
      );
      return (grid: grid, modelled: stored['modelled'] == true);
    } on Object {
      // Corruption and concurrent eviction both behave like cache misses.
      return null;
    }
  }

  Future<DepthGrid?> savedArea(DepthArea area, {bool forCasting = false}) =>
      _assembled(area, forCasting: forCasting);

  /// Only public keys go to the backend. Exact clipping stays on the phone.
  Future<DepthGrid?> refreshArea(
    DepthArea area, {
    bool forCasting = false,
  }) async {
    if (!_safeId.hasMatch(area.waterbodyId)) return null;
    final key = area.requestKey;
    final update = _areaRequests.putIfAbsent(
      key,
      () => _downloadArea(area).whenComplete(() {
        unawaited(_areaRequests.remove(key));
      }),
    );
    final result = await update;
    return await _assembled(area, forCasting: forCasting, fresh: result);
  }

  Future<void> prefetchArea(DepthArea area) async {
    try {
      await refreshArea(area);
    } on AppFailure {
      // Prefetch is optional; the map retries on selection.
    }
  }

  Future<_AreaResult> _downloadArea(DepthArea area) async {
    final response = await _api.post(
      '/waterbodies/${area.waterbodyId}/depth-grid/tiles',
      data: {'tiles': area.tileKeys},
    );
    final data = response['data'];
    if (data is! Map<String, Object?> ||
        data['waterbody_id'] != area.waterbodyId ||
        data['fused_enabled'] is! bool ||
        data['model_enabled'] is! bool ||
        data['tiles'] is! List<Object?>) {
      throw const UnexpectedFailure(FormatException('Invalid depth area'));
    }
    final returned = <String>{};
    final tiles = <_TileResult>[];
    for (final raw in data['tiles']! as List<Object?>) {
      if (raw is! Map<String, Object?> ||
          raw['key'] is! String ||
          raw['status'] is! String ||
          !area.tileKeys.contains(raw['key']) ||
          !returned.add(raw['key']! as String) ||
          raw['modelled'] is! bool ||
          (raw['grid'] != null && raw['grid'] is! Map<String, Object?>)) {
        throw const UnexpectedFailure(
          FormatException('Invalid public depth tile'),
        );
      }
      final grid = raw['grid'] as Map<String, Object?>?;
      if (grid != null && grid['waterbody_id'] != area.waterbodyId) {
        throw const UnexpectedFailure(
          FormatException('Depth grid belongs to another waterbody'),
        );
      }
      DepthGrid? decoded;
      var status = raw['status']! as String;
      if (grid != null) {
        try {
          final candidate = DepthGrid.fromJson(grid);
          if (candidate.hasCells) decoded = candidate;
        } on Object {
          // One damaged raster must not replace a valid cached tile.
        }
        if (decoded == null) status = 'busy';
      }
      tiles.add((
        key: raw['key']! as String,
        status: status,
        modelled: raw['modelled']! as bool,
        grid: decoded == null ? null : grid,
        decoded: decoded,
      ));
    }
    if (returned.length != area.tileKeys.length) {
      throw const UnexpectedFailure(
        FormatException('Incomplete depth area response'),
      );
    }
    final result = (
      tiles: tiles,
      fusedEnabled: data['fused_enabled']! as bool,
      modelEnabled: data['model_enabled']! as bool,
    );
    final write = _cacheWrite.then((_) => _persist(area.waterbodyId, result));
    _cacheWrite = write.onError<Object>((_, _) {});
    try {
      await write;
    } on FileSystemException {
      // The downloaded data is still usable when local storage is full.
    }
    return result;
  }

  Future<void> _persist(String waterbody, _AreaResult result) async {
    final dir = await _directory();
    await dir.create(recursive: true);
    if (!result.fusedEnabled) {
      final legacy = await _file(waterbody);
      if (legacy != null && legacy.existsSync()) await legacy.delete();
    }
    for (final tile in result.tiles) {
      final file = _tileFile(dir, waterbody, tile.key);
      final incoming = tile.grid;
      if (incoming != null) {
        if (result.fusedEnabled && tile.modelled) {
          final saved = await _readTile(file, waterbody);
          if (saved != null && !saved.modelled) continue;
        }
        await _saveFile(file, {'modelled': tile.modelled, 'grid': incoming});
      } else if (file.existsSync()) {
        final saved = await _readTile(file, waterbody);
        if (tile.status == 'outside_waterbody' ||
            saved == null ||
            (saved.modelled ? !result.modelEnabled : !result.fusedEnabled)) {
          await file.delete();
        }
      }
    }
    await _trim(dir);
  }

  Future<DepthGrid?> _assembled(
    DepthArea area, {
    required bool forCasting,
    _AreaResult? fresh,
  }) async {
    if (!_safeId.hasMatch(area.waterbodyId)) return null;
    final dir = await _directory();
    DepthGrid? legacy;
    var readLegacy = false;
    final tiles = <DepthGridTile>[];
    final credits = <String>{};
    final relief = <(String, ReliefMapView)>[];
    String? latest;
    var modelFallback = false;
    final incoming = {
      for (final tile in fresh?.tiles ?? const <_TileResult>[]) tile.key: tile,
    };
    for (final key in area.tileKeys) {
      final fetched = incoming[key];
      if (fetched?.status == 'outside_waterbody') continue;
      _SavedTile? tile;
      if (fetched?.decoded case final DepthGrid decoded) {
        tile = (grid: decoded, modelled: fetched!.modelled);
      }
      final saved = tile == null || tile.modelled
          ? await _readTile(
              _tileFile(dir, area.waterbodyId, key),
              area.waterbodyId,
            )
          : null;
      if (saved != null &&
          (tile == null || tile.modelled && !saved.modelled) &&
          (saved.modelled
              ? fresh?.modelEnabled != false
              : fresh?.fusedEnabled != false)) {
        tile = saved;
      }
      if ((tile == null || forCasting && tile.modelled) &&
          fresh?.fusedEnabled != false) {
        if (!readLegacy) {
          readLegacy = true;
          try {
            legacy = await this.saved(area.waterbodyId);
          } on Object {
            // An older cache may be corrupt or evicted during the lookup.
          }
        }
        if (legacy != null) tile = (grid: legacy, modelled: false);
      }
      if (tile == null || forCasting && tile.modelled) continue;
      final bounds = DepthArea.bounds(key);
      final grid = tile.grid;
      final visible = [
        for (final part in grid.tiles) ?part.within(area, bounds),
      ];
      if (visible.isEmpty) continue;
      tiles.addAll(visible);
      if (grid.attribution case final String credit) credits.add(credit);
      if (grid.latestImageDate case final String date
          when latest == null || date.compareTo(latest) > 0) {
        latest = date;
      }
      modelFallback |= tile.modelled;
      if (grid.profileRelief case final ReliefMapView view) {
        relief.add((key, view));
      }
    }
    final pending =
        fresh?.tiles.any(
          (tile) => tile.status == 'pending' || tile.status == 'busy',
        ) ??
        false;
    if (tiles.isEmpty && fresh == null) return null;
    return DepthGrid(
      waterbodyId: area.waterbodyId,
      status: tiles.isNotEmpty
          ? DepthGrid.available
          : pending
          ? DepthGrid.pending
          : DepthGrid.unavailable,
      tiles: List.unmodifiable(tiles),
      attribution: credits.isEmpty ? null : credits.join('; '),
      latestImageDate: latest,
      profileRelief: _localRelief(area, relief),
      reliefPending: pending,
      hasModelFallback: modelFallback,
      hasPendingTiles: pending,
    );
  }

  ReliefMapView? _localRelief(
    DepthArea area,
    List<(String, ReliefMapView)> parts,
  ) {
    bool inside(List<Object?> coordinates) {
      if (coordinates.length >= 2 &&
          coordinates[0] is num &&
          coordinates[1] is num) {
        return area.contains(
          (coordinates[1]! as num).toDouble(),
          (coordinates[0]! as num).toDouble(),
        );
      }
      return coordinates.isNotEmpty &&
          coordinates.every((value) => value is List<Object?> && inside(value));
    }

    final features = <Map<String, Object?>>[];
    for (final (key, view) in parts) {
      for (final feature
          in (view.collection['features']! as List<Object?>)
              .whereType<Map<String, Object?>>()) {
        final geometry = feature['geometry'] as Map<String, Object?>?;
        if (geometry?['coordinates'] case final List<Object?> coordinates
            when inside(coordinates)) {
          features.add({...feature, 'id': '$key/${feature['id']}'});
        }
      }
    }
    if (features.isEmpty) return null;
    return ReliefMapView(
      body: area.waterbodyId,
      dataset: ReliefMapView.profileDataset,
      collection: {'type': 'FeatureCollection', 'features': features},
      key: jsonEncode([
        for (final (key, view) in parts) [key, view.key],
        for (final feature in features) feature['id'],
      ]),
      attributions: {for (final (_, view) in parts) ...view.attributions}
          .toList(),
      profile: true,
      scoped: true,
    );
  }

  Future<void> _saveFile(File file, Map<String, Object?> data) async {
    final encoded = jsonEncode(data);
    if (utf8.encode(encoded).length > cacheBytes) return;
    final tmp = File('${file.path}.tmp');
    try {
      await tmp.writeAsString(encoded, flush: true);
      await tmp.rename(file.path);
    } finally {
      if (tmp.existsSync()) await tmp.delete();
    }
  }

  /// The saved grid, or null; never waits for the network.
  Future<DepthGrid?> saved(String waterbodyId) async {
    final file = await _file(waterbodyId);
    if (file == null || !file.existsSync()) {
      return null;
    }
    try {
      final grid = DepthGrid.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, Object?>,
      );
      await file.setLastModified(DateTime.now());
      return grid;
    } on FormatException {
      await file.delete();
      return null;
    }
  }

  /// Downloads the grid, saving it when it is available, and queues the
  /// computation of a grid that does not exist yet. Throws the API client's
  /// failure when offline; the caller keeps showing the saved grid then.
  Future<DepthGrid?> refresh(String waterbodyId) async {
    final file = await _file(waterbodyId);
    if (file == null) {
      return null;
    }
    final response = await _api.get('/waterbodies/$waterbodyId/depth-grid');
    final data = response['data']! as Map<String, Object?>;
    final grid = DepthGrid.fromJson(data);
    switch (grid.status) {
      case DepthGrid.available:
        await file.parent.create(recursive: true);
        await _saveFile(file, data);
        await _trim(file.parent);
        if (grid.reliefCurrent) {
          _reliefQueued.remove(waterbodyId);
        } else {
          try {
            if (await _request(waterbodyId) == DepthGrid.pending) {
              _reliefQueued.add(waterbodyId);
            }
          } on AppFailure {
            // Keep the available depth grid if the relief request fails.
          }
          if (_reliefQueued.contains(waterbodyId)) {
            return DepthGrid.fromJson(data, reliefPending: true);
          }
        }
      case DepthGrid.providerDisabled:
        // The source may no longer be shown: the saved copy goes too.
        if (file.existsSync()) await file.delete();
      case DepthGrid.notComputed:
        // Asked earlier in this session: the queue has it, so it is pending.
        final status = await _request(waterbodyId) ?? DepthGrid.pending;
        return DepthGrid(waterbodyId: waterbodyId, status: status, tiles: []);
    }
    return grid;
  }

  /// Queues the grid of a waterbody the user cares about (e.g. a new
  /// favourite). Fire-and-forget: offline or a refusal is ignored, the map
  /// asks again when the waterbody is opened.
  Future<void> requestQuietly(String waterbodyId) async {
    if (!_safeId.hasMatch(waterbodyId)) return;
    try {
      await _request(waterbodyId);
    } on AppFailure {
      // Nothing to do: the request is repeated when the map needs the grid.
    }
  }

  /// POSTs the request once per session; returns the server's status, or
  /// null when it was already asked in this session.
  Future<String?> _request(String waterbodyId) async {
    if (_requested.contains(waterbodyId)) return null;
    final response = await _api.post(
      '/waterbodies/$waterbodyId/depth-grid/request',
    );
    _requested.add(waterbodyId);
    final data = response['data'] as Map<String, Object?>?;
    return data?['status'] as String? ?? DepthGrid.pending;
  }

  Future<void> _trim(Directory dir) async {
    final files = [
      for (final file in dir.listSync().whereType<File>())
        if (file.path.endsWith('.json')) (file, file.statSync()),
    ]..sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
    var legacy = 0;
    var spatial = 0;
    var bytes = 0;
    for (final (file, stats) in files) {
      if (stats.type != FileSystemEntityType.file) continue;
      final isTile = file.uri.pathSegments.last.contains('_');
      final size = stats.size;
      if ((isTile ? ++spatial > _spatialLimit : ++legacy > savedLimit) ||
          bytes + size > cacheBytes) {
        await file.delete();
      } else {
        bytes += size;
      }
    }
  }
}

final depthGridRepositoryProvider = Provider<DepthGridRepository>(
  (ref) => DepthGridRepository(ref.watch(apiClientProvider)),
);
