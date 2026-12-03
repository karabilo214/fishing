import 'dart:convert';
import 'dart:io';

import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// Keeps fused depth grids on the phone so the map and casting-square choice
/// work at the water without a network (Offline First, ADR-0062).
///
/// Grids are binary-heavy and per waterbody, so they live as files next to
/// the database rather than in it; at most [savedLimit] are kept, the least
/// recently used are dropped first.
class DepthGridRepository {
  new(this._api, {Future<Directory> Function()? directory})
    : _directory = directory ?? _defaultDirectory;

  final ApiClient _api;
  final Future<Directory> Function() _directory;

  static const savedLimit = 50;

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

  /// Downloads the grid and saves it. Throws the API client's failure when
  /// offline; the caller keeps showing the saved grid then.
  Future<DepthGrid?> refresh(String waterbodyId) async {
    final file = await _file(waterbodyId);
    if (file == null) {
      return null;
    }
    final response = await _api.get('/waterbodies/$waterbodyId/depth-grid');
    final data = response['data']! as Map<String, Object?>;
    final grid = DepthGrid.fromJson(data);
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    await tmp.rename(file.path);
    await _trim(file.parent);
    return grid;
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
