import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Base map choice and waterbody facts for the map screen.
class MapRepository {
  const new(this._db, this._api);

  final AppDatabase _db;
  final ApiClient _api;

  static const _basemapsKey = 'map.basemaps';

  /// The saved choice, or the built-in default; never waits for the network.
  Future<Basemap> savedBasemap() async {
    final row = await (_db.select(
      _db.syncState,
    )..where((s) => s.key.equals(_basemapsKey))).getSingleOrNull();
    if (row == null) {
      return Basemap.fallback;
    }
    final list = (jsonDecode(row.value) as List<Object?>)
        .cast<Map<String, Object?>>();
    return list.isEmpty ? Basemap.fallback : Basemap.fromJson(list.first);
  }

  /// Refreshes the list from the server; keeps the saved one on failure.
  Future<Basemap> refreshBasemap() async {
    final response = await _api.get('/map/basemaps');
    final list = (response['data']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .map(Basemap.fromJson)
        .toList();
    if (list.isEmpty) {
      return await savedBasemap();
    }
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: _basemapsKey,
            value: jsonEncode([for (final b in list) b.toJson()]),
          ),
        );
    return list.first;
  }

  /// The waterbody under or next to a tapped point, or null.
  Future<WaterbodySummary?> waterbodyAt(
    double latitude,
    double longitude,
  ) async {
    final response = await _api.get(
      '/waterbodies/nearby',
      query: {
        // A tapped point, not the user's position; ~10 m is enough.
        'lat': _round(latitude),
        'lon': _round(longitude),
        'radius_m': searchRadiusM,
        'limit': 1,
      },
    );
    final data = response['data']! as List<Object?>;
    return data.isEmpty
        ? null
        : WaterbodySummary.fromJson(data.first! as Map<String, Object?>);
  }

  Future<WaterbodyDepths> depths(String waterbodyId) async {
    final response = await _api.get('/waterbodies/$waterbodyId/depths');
    return WaterbodyDepths.fromJson(response['data']! as Map<String, Object?>);
  }

  /// A tap within this distance of the shore still selects the waterbody.
  static const searchRadiusM = 300;

  static double _round(double value) => (value * 1e4).roundToDouble() / 1e4;
}

final mapRepositoryProvider = Provider<MapRepository>(
  (ref) => MapRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
  ),
);
