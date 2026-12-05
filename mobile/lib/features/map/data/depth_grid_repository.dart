import 'dart:convert';
import 'dart:io';

import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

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
  new(this._api, {Future<Directory> Function()? directory})
    : _directory = directory ?? _defaultDirectory;

  final ApiClient _api;
  final Future<Directory> Function() _directory;

  static const savedLimit = 50;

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
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(jsonEncode(data), flush: true);
        await tmp.rename(file.path);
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
    final files =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList()
          ..sort(
            (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
          );
    for (final old in files.skip(savedLimit)) {
      await old.delete();
    }
  }
}

final depthGridRepositoryProvider = Provider<DepthGridRepository>(
  (ref) => DepthGridRepository(ref.watch(apiClientProvider)),
);
