import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/domain/outline.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Base map choice and waterbody facts for the map screen.
class MapRepository {
  const new(this._db, this._api, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final ApiClient _api;
  final DateTime Function() _clock;

  /// Opened waterbodies kept on the phone; the least recently viewed go first.
  static const savedLimit = 50;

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

  /// A waterbody saved earlier whose water contains the point, or null.
  /// Reads only the local database.
  Future<WaterbodyFacts?> savedAt(double latitude, double longitude) async {
    final t = _db.waterbodyCards;
    final candidates =
        await (_db.select(t)..where(
              (c) =>
                  c.minLatitude.isSmallerOrEqualValue(latitude) &
                  c.maxLatitude.isBiggerOrEqualValue(latitude) &
                  c.minLongitude.isSmallerOrEqualValue(longitude) &
                  c.maxLongitude.isBiggerOrEqualValue(longitude),
            ))
            .get();
    for (final row in candidates) {
      final outline = Outline.fromGeoJson(
        jsonDecode(row.outline) as Map<String, Object?>,
      );
      if (outline.contains(latitude, longitude)) {
        await (_db.update(t)..where((c) => c.id.equals(row.id))).write(
          WaterbodyCardsCompanion(viewedAt: Value(_clock())),
        );
        return _facts(row);
      }
    }
    return null;
  }

  /// Asks the server for the waterbody at a tapped point and saves what it
  /// returns. Null when there is no known waterbody there.
  Future<WaterbodyFacts?> fetchAt(double latitude, double longitude) async {
    final summary = await waterbodyAt(latitude, longitude);
    if (summary == null) {
      return null;
    }
    final (card, depthsData) = await (
      _api.get('/waterbodies/${summary.id}'),
      _api.get('/waterbodies/${summary.id}/depths'),
    ).wait;
    final cardData = Map.of(card['data']! as Map<String, Object?>);
    final geometry = cardData.remove('geometry');
    final outline = geometry is Map<String, Object?>
        ? Outline.fromGeoJson(geometry)
        : null;
    final saved = await _row(summary.id);
    final facts = WaterbodyFacts(
      summary: summary,
      depths: WaterbodyDepths.fromJson(
        depthsData['data']! as Map<String, Object?>,
      ),
      fetchedAt: _clock(),
      details: WaterbodyDetails.fromJson(cardData),
      outline: outline,
      // Weather has its own age; a refresh of the rest keeps it.
      weather: saved == null ? null : _weather(saved),
      weatherFetchedAt: saved?.weatherFetchedAt,
    );
    if (geometry is Map<String, Object?>) {
      await _save(facts, geometry, depthsData['data'], cardData);
    }
    return facts;
  }

  /// Current weather over the waterbody, reused for
  /// [WaterbodyFacts.weatherRefreshAfter]. The point inside the waterbody is
  /// rounded to the same 0.01° grid as the home screen.
  Future<WaterbodyFacts> refreshWeather(WaterbodyFacts facts) async {
    final details = facts.details;
    final now = _clock();
    if (details == null || !facts.weatherIsStale(now)) {
      return facts;
    }
    final point = GridPoint.rounded(
      details.centroidLatitude,
      details.centroidLongitude,
    );
    final response = await _api.get(
      '/weather/forecast',
      query: {'lat': point.latitude, 'lon': point.longitude},
    );
    final data = response['data']! as Map<String, Object?>;
    await (_db.update(
      _db.waterbodyCards,
    )..where((c) => c.id.equals(facts.summary.id))).write(
      WaterbodyCardsCompanion(
        weather: Value(jsonEncode(data)),
        weatherFetchedAt: Value(now),
      ),
    );
    return facts.withWeather(ForecastFacts.fromJson(data), now);
  }

  /// By car from the user's approximate position (already on the 0.01°
  /// grid) to the nearest shore point.
  Future<TravelEstimate> travel(String waterbodyId, GridPoint from) async {
    final response = await _api.get(
      '/waterbodies/$waterbodyId/route',
      query: {'lat': from.latitude, 'lon': from.longitude, 'mode': 'driving'},
    );
    return TravelEstimate.fromJson(response['data']! as Map<String, Object?>);
  }

  Future<WaterbodyCardRow?> _row(String id) => (_db.select(
    _db.waterbodyCards,
  )..where((c) => c.id.equals(id))).getSingleOrNull();

  static ForecastFacts? _weather(WaterbodyCardRow row) => row.weather == null
      ? null
      : ForecastFacts.fromJson(
          jsonDecode(row.weather!) as Map<String, Object?>,
        );

  Future<void> _save(
    WaterbodyFacts facts,
    Map<String, Object?> geometry,
    Object? depths,
    Map<String, Object?> details,
  ) async {
    final bounds = Outline.fromGeoJson(geometry).bounds;
    final t = _db.waterbodyCards;
    await _db.transaction(() async {
      await _db
          .into(t)
          .insertOnConflictUpdate(
            WaterbodyCardsCompanion.insert(
              id: facts.summary.id,
              name: Value(facts.summary.name),
              outline: jsonEncode(geometry),
              minLatitude: bounds.minLatitude,
              minLongitude: bounds.minLongitude,
              maxLatitude: bounds.maxLatitude,
              maxLongitude: bounds.maxLongitude,
              depths: jsonEncode(depths),
              details: Value(jsonEncode(details)),
              // Weather columns are left out: an update keeps them.
              fetchedAt: facts.fetchedAt,
              viewedAt: facts.fetchedAt,
            ),
          );
      final keep = _db.selectOnly(t)
        ..addColumns([t.id])
        ..orderBy([OrderingTerm.desc(t.viewedAt)])
        ..limit(savedLimit);
      await (_db.delete(t)..where((c) => c.id.isNotInQuery(keep))).go();
    });
  }

  static WaterbodyFacts _facts(WaterbodyCardRow row) => WaterbodyFacts(
    summary: WaterbodySummary(id: row.id, name: row.name, distanceM: null),
    depths: WaterbodyDepths.fromJson(
      jsonDecode(row.depths) as Map<String, Object?>,
    ),
    fetchedAt: row.fetchedAt,
    details: row.details == null
        ? null
        : WaterbodyDetails.fromJson(
            jsonDecode(row.details!) as Map<String, Object?>,
          ),
    outline: Outline.fromGeoJson(
      jsonDecode(row.outline) as Map<String, Object?>,
    ),
    weather: _weather(row),
    weatherFetchedAt: row.weatherFetchedAt,
  );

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
