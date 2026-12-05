import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/domain/outline.dart';
import 'package:fishtactix/features/map/domain/waterbody_names.dart';
import 'package:fishtactix/features/relief/data/relief_repository.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Base map choice and waterbody facts for the map screen.
class MapRepository {
  new(
    this._db,
    this._api, {
    DateTime Function()? clock,
    bool Function(String)? isOwner,
    this._refreshRelief,
  }) : _clock = clock ?? DateTime.now,
       _isOwner = isOwner ?? _anyOwner;

  final AppDatabase _db;
  final ApiClient _api;
  final DateTime Function() _clock;
  final bool Function(String) _isOwner;
  final Future<void> Function(String, Map<String, Object?>)? _refreshRelief;
  bool _closed = false;
  int _sessionGeneration = 0;

  static bool _anyOwner(String ownerId) => true;
  void dispose() => _closed = true;

  /// Cancels pending private writes across a session transition, including
  /// logout followed by another guest with the same local identity.
  void invalidateSession() {
    _sessionGeneration++;
  }

  /// Storage budget for viewed waterbodies and each owner's route cache.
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

  /// Downloads nearby public outlines by coarse cell and selects locally.
  Future<WaterbodyFacts?> discoverAt(GridPoint point, GridPoint coarse) async {
    final response = await _api.get(
      '/waterbodies/nearby',
      query: {
        'lat': coarse.latitude,
        'lon': coarse.longitude,
        'radius_m': 1200,
        'limit': 20,
      },
    );
    final data = response['data']! as List<Object?>;
    // Nearby already includes outlines. Resolve using the same geometry as
    // the map without sending the precise device fix to the server.
    WaterbodySummary? match;
    var nearest = searchRadiusM.toDouble();
    for (final raw in data) {
      if (raw is! Map<String, Object?>) continue;
      final geometry = raw['outline_preview'];
      if (geometry is! Map<String, Object?>) continue;
      final outline = Outline.fromGeoJson(geometry);
      final distance = outline.contains(point.latitude, point.longitude)
          ? 0.0
          : outline.distanceMeters(point.latitude, point.longitude);
      if (distance < nearest) {
        nearest = distance;
        match = WaterbodySummary.fromJson(raw);
      }
    }
    return match == null
        ? null
        : await fetchAt(coarse.latitude, coarse.longitude, candidate: match);
  }

  Future<WaterbodyDepths> depths(String waterbodyId) async {
    final response = await _api.get('/waterbodies/$waterbodyId/depths');
    return WaterbodyDepths.fromJson(response['data']! as Map<String, Object?>);
  }

  /// A waterbody saved earlier whose water contains the point, or null.
  /// Reads only the local database.
  Future<WaterbodyFacts?> savedAt(double latitude, double longitude) async {
    final t = _db.waterbodyCards;
    const latMargin = searchRadiusM / 111320;
    final lonMargin =
        latMargin / math.max(math.cos(latitude * math.pi / 180), 0.01);
    final candidates =
        await (_db.select(t)..where(
              (c) =>
                  c.minLatitude.isSmallerOrEqualValue(latitude + latMargin) &
                  c.maxLatitude.isBiggerOrEqualValue(latitude - latMargin) &
                  c.minLongitude.isSmallerOrEqualValue(longitude + lonMargin) &
                  c.maxLongitude.isBiggerOrEqualValue(longitude - lonMargin),
            ))
            .get();
    WaterbodyCardRow? closest;
    var bestDistance = double.infinity;
    var bestPriority = 3;
    for (final row in candidates) {
      final outline = Outline.fromGeoJson(
        jsonDecode(row.outline) as Map<String, Object?>,
      );
      final distance = outline.contains(latitude, longitude)
          ? 0.0
          : outline.isCenterLine
          ? outline.distanceMeters(latitude, longitude)
          : double.infinity;
      final kind = row.details == null
          ? null
          : (jsonDecode(row.details!) as Map<String, Object?>)['kind'];
      final river = outline.isCenterLine || kind == 'river';
      final rank = river && distance <= 10 ? 0.0 : distance;
      final priority = river ? (outline.isCenterLine ? 1 : 0) : 2;
      if (distance <= searchRadiusM &&
          (rank < bestDistance ||
              rank == bestDistance && priority < bestPriority)) {
        bestDistance = rank;
        bestPriority = priority;
        closest = row;
      }
    }
    if (closest != null) {
      await (_db.update(t)..where((c) => c.id.equals(closest!.id))).write(
        WaterbodyCardsCompanion(viewedAt: Value(_clock())),
      );
      return _facts(closest);
    }
    return null;
  }

  /// Asks the server for the waterbody at a tapped point and saves what it
  /// returns. Null when there is no known waterbody there.
  Future<WaterbodyFacts?> fetchAt(
    double latitude,
    double longitude, {
    WaterbodySummary? candidate,
  }) async {
    final summary = candidate ?? await waterbodyAt(latitude, longitude);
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
      summary: WaterbodySummary(
        id: summary.id,
        name: cardData['name'] as String? ?? summary.name,
        distanceM: summary.distanceM,
        names: WaterbodyNames.fromJson(cardData),
      ),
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
      if (!_closed && _refreshRelief != null) {
        unawaited(
          _refreshReliefQuietly(
            summary.id,
            depthsData['data']! as Map<String, Object?>,
          ),
        );
      }
    }
    return facts;
  }

  Future<void> _refreshReliefQuietly(
    String body,
    Map<String, Object?> depths,
  ) async {
    if (_closed) return;
    try {
      await _refreshRelief?.call(body, depths);
    } on Object {
      /* Optional public-source prefetch must not prevent opening the map. */
    }
  }

  static String _sectionWeatherKey(GridPoint point) =>
      'river-weather/${point.latitude}/${point.longitude}';

  /// A river tap uses that location, including its own local weather cache.
  Future<WaterbodyFacts> atSection(
    WaterbodyFacts facts,
    double latitude,
    double longitude,
  ) async {
    if (facts.details?.kind != WaterbodyKind.river) return facts;
    final point = GridPoint.rounded(latitude, longitude);
    final saved =
        await (_db.select(_db.weatherSnapshots)
              ..where((row) => row.kind.equals(_sectionWeatherKey(point))))
            .getSingleOrNull();
    return facts.atSection(
      (latitude: latitude, longitude: longitude),
      weather: saved == null
          ? null
          : ForecastFacts.fromJson(
              jsonDecode(saved.payload) as Map<String, Object?>,
            ),
      weatherFetchedAt: saved?.fetchedAt,
    );
  }

  /// Current weather over the waterbody, reused for
  /// [WaterbodyFacts.weatherRefreshAfter]. The point inside the waterbody is
  /// rounded to the same 0.01° grid as the home screen.
  Future<WaterbodyFacts> refreshWeather(WaterbodyFacts facts) async {
    final generation = _sessionGeneration;
    final point = facts.weatherLocation;
    final now = _clock();
    if (_closed || point == null || !facts.weatherIsStale(now)) {
      return facts;
    }
    final session = facts.section == null ? null : await _sessionFingerprint();
    if (_closed || generation != _sessionGeneration) return facts;
    final response = await _api.get(
      '/weather/forecast',
      query: {'lat': point.latitude, 'lon': point.longitude},
    );
    if (_closed || generation != _sessionGeneration) return facts;
    late Map<String, Object?> data;
    late ForecastFacts parsed;
    try {
      final raw = response['data'];
      if (raw is! Map<String, Object?>) {
        throw const FormatException('Missing waterbody weather response.');
      }
      parsed = ForecastFacts.fromJson(raw);
      data = raw;
    } on Object {
      throw const UnexpectedFailure(
        FormatException('Invalid waterbody weather response.'),
      );
    }
    if (facts.section != null) {
      var written = false;
      await _db.transaction(() async {
        if (_closed || generation != _sessionGeneration) return;
        final currentSession = await _sessionFingerprint();
        if (_closed ||
            generation != _sessionGeneration ||
            currentSession != session) {
          return;
        }
        final t = _db.weatherSnapshots;
        await _db
            .into(t)
            .insertOnConflictUpdate(
              WeatherSnapshotsCompanion.insert(
                kind: _sectionWeatherKey(point),
                latitude: point.latitude,
                longitude: point.longitude,
                payload: jsonEncode(data),
                fetchedAt: now,
              ),
            );
        final keep = _db.selectOnly(t)
          ..addColumns([t.kind])
          ..where(t.kind.like('river-weather/%'))
          ..orderBy([OrderingTerm.desc(t.fetchedAt)])
          ..limit(savedLimit);
        await (_db.delete(t)..where(
              (r) => r.kind.like('river-weather/%') & r.kind.isNotInQuery(keep),
            ))
            .go();
        written = true;
      });
      if (!written) return facts;
    } else {
      await (_db.update(
        _db.waterbodyCards,
      )..where((c) => c.id.equals(facts.summary.id))).write(
        WaterbodyCardsCompanion(
          weather: Value(jsonEncode(data)),
          weatherFetchedAt: Value(now),
        ),
      );
    }
    return facts.withWeather(parsed, now);
  }

  /// SQLite is the only source for an opened card, including section weather.
  Stream<WaterbodyFacts?> watchWaterbody(String id, {RiverSection? section}) =>
      _db
          .customSelect(
            'SELECT 1',
            readsFrom: {_db.waterbodyCards, _db.weatherSnapshots},
          )
          .watch()
          .asyncMap((_) async {
            if (_closed) return null;
            final row = await _row(id);
            if (_closed || row == null) return null;
            final facts = _facts(row);
            return section == null
                ? facts
                : await atSection(facts, section.latitude, section.longitude);
          });

  /// A historical route for this exact owner, origin, destination and mode.
  /// Watching never refreshes the network or assigns an artificial expiry.
  Stream<SavedTravelEstimate?> watchTravel(
    String ownerId,
    String waterbodyId,
    GridPoint from, {
    RiverSection? section,
    String mode = 'driving',
  }) {
    final key = _travelKey(waterbodyId, from, section, mode);
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.waterbodyTravelSnapshots, _db.syncState},
        )
        .watch()
        .asyncMap((_) async {
          if (!await _authorised(ownerId)) return null;
          final row =
              await (_db.select(_db.waterbodyTravelSnapshots)..where(
                    (r) => r.ownerId.equals(ownerId) & r.contextKey.equals(key),
                  ))
                  .getSingleOrNull();
          if (row == null || !await _authorised(ownerId)) return null;
          return SavedTravelEstimate(
            estimate: TravelEstimate.fromJson(
              jsonDecode(row.payload) as Map<String, Object?>,
            ),
            fetchedAt: row.fetchedAt,
          );
        });
  }

  /// From an approximate origin to the catalogue shore or chosen section.
  /// An owner persists the observation; legacy calls remain read-only.
  Future<TravelEstimate> travel(
    String waterbodyId,
    GridPoint from, {
    RiverSection? section,
    String? ownerId,
    String mode = 'driving',
  }) async {
    final generation = _sessionGeneration;
    if (ownerId != null &&
        (!await _authorised(ownerId) || generation != _sessionGeneration)) {
      _unauthorised();
    }
    final point = GridPoint.rounded(from.latitude, from.longitude);
    final response = await _api.get(
      '/waterbodies/$waterbodyId/route',
      query: {
        'lat': point.latitude,
        'lon': point.longitude,
        'mode': mode,
        if (section != null) 'destination_lat': _round(section.latitude),
        if (section != null) 'destination_lon': _round(section.longitude),
      },
    );
    final data = response['data'];
    late TravelEstimate estimate;
    try {
      if (data is! Map<String, Object?> ||
          data['waterbody_id'] != waterbodyId ||
          data['mode'] != mode ||
          !data.containsKey('route')) {
        throw const FormatException(
          'Route context does not match the request.',
        );
      }
      estimate = TravelEstimate.fromJson(data);
    } on Object catch (error) {
      throw UnexpectedFailure(error);
    }
    if (ownerId != null && !_closed && generation == _sessionGeneration) {
      await _db.transaction(() async {
        if (!await _authorised(ownerId) || generation != _sessionGeneration) {
          return;
        }
        await _db
            .into(_db.waterbodyTravelSnapshots)
            .insertOnConflictUpdate(
              WaterbodyTravelSnapshotsCompanion.insert(
                ownerId: ownerId,
                contextKey: _travelKey(waterbodyId, point, section, mode),
                waterbodyId: waterbodyId,
                payload: jsonEncode(data),
                fetchedAt: _clock().toUtc(),
              ),
            );
        await _trimTravel(
          ownerId,
          _travelKey(waterbodyId, point, section, mode),
        );
      });
    }
    return estimate;
  }

  Future<void> _trimTravel(String ownerId, String currentKey) async {
    final t = _db.waterbodyTravelSnapshots;
    final keep = _db.selectOnly(t)
      ..addColumns([t.contextKey])
      ..where(t.ownerId.equals(ownerId))
      ..orderBy([
        // A just-saved row is retained even if the clock has equal timestamps.
        OrderingTerm.desc(t.contextKey.equals(currentKey)),
        OrderingTerm.desc(t.fetchedAt),
        OrderingTerm.asc(t.contextKey),
      ])
      ..limit(savedLimit);
    await (_db.delete(t)..where(
          (row) =>
              row.ownerId.equals(ownerId) & row.contextKey.isNotInQuery(keep),
        ))
        .go();
  }

  static String _travelKey(
    String id,
    GridPoint from,
    RiverSection? section,
    String mode,
  ) {
    final point = GridPoint.rounded(from.latitude, from.longitude);
    return jsonEncode([
      id,
      point.latitude,
      point.longitude,
      mode,
      if (section != null)
        [_round(section.latitude), _round(section.longitude)]
      else
        null,
    ]);
  }

  /// The fingerprint lives only during a section request.
  /// Account payloads never leave RAM or appear in errors/logs.
  Future<String> _sessionFingerprint() async {
    final rows =
        await (_db.select(_db.syncState)
              ..where((row) => row.key.isIn(['account', 'guest_mode']))
              ..orderBy([(row) => OrderingTerm.asc(row.key)]))
            .get();
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              for (final row in rows) [row.key, row.value],
            ]),
          ),
        )
        .toString();
  }

  Future<bool> _authorised(String ownerId) async {
    if (_closed || !_isOwner(ownerId)) return false;
    final account = await (_db.select(
      _db.syncState,
    )..where((s) => s.key.equals('account'))).getSingleOrNull();
    if (_closed || !_isOwner(ownerId)) return false;
    if (ownerId == guestUserId) {
      if (account != null) return false;
      final guest = await (_db.select(
        _db.syncState,
      )..where((s) => s.key.equals('guest_mode'))).getSingleOrNull();
      return !_closed && _isOwner(ownerId) && guest?.value == '1';
    }
    if (account == null) return false;
    try {
      final value = jsonDecode(account.value);
      return value is Map<String, Object?> && value['id'] == ownerId;
    } on FormatException {
      return false;
    }
  }

  static Never _unauthorised() => throw const ApiFailure(
    status: 401,
    code: 'unauthenticated',
    title: 'Active local owner required.',
  );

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
    summary: WaterbodySummary(
      id: row.id,
      name: row.name,
      distanceM: null,
      names: row.details == null
          ? const WaterbodyNames()
          : WaterbodyNames.fromJson(
              jsonDecode(row.details!) as Map<String, Object?>,
            ),
    ),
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

final mapRepositoryProvider = Provider<MapRepository>((ref) {
  final repository = MapRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
    isOwner: (ownerId) => ref.read(favoritesOwnerProvider) == ownerId,
    refreshRelief: (body, depths) =>
        ref.read(reliefRepositoryProvider).refreshMeasuredSources(body, depths),
  );
  ref
    ..listen(favoritesOwnerProvider, (previous, next) {
      if (previous != next) repository.invalidateSession();
    })
    ..onDispose(repository.dispose);
  return repository;
});
