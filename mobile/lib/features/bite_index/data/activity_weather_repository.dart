import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

export 'package:fishtactix/features/bite_index/domain/activity_weather_facts.dart';

/// Waterbody weather, with no substitution from another phone location.
class ActivityWeatherRepository {
  new(
    this.db,
    this.api, {
    DateTime Function()? clock,
    Stream<void> Function()? ticks,
  }) : _clock = clock ?? DateTime.now,
       _ticks = ticks ?? _periodicChecks;
  final AppDatabase db;
  final ApiClient api;
  final DateTime Function() _clock;
  final Stream<void> Function() _ticks;
  final _inFlight = <GridPoint, Future<void>>{};
  final _attempted = <GridPoint, DateTime>{};
  static const prefix = 'activity-weather/';
  static const cacheLifetime = Duration(hours: 1);
  static const refreshAfter = Duration(minutes: 30);
  static const retryAfter = Duration(minutes: 5);

  static Stream<void> _periodicChecks() =>
      Stream.periodic(const Duration(minutes: 1));

  Stream<ForecastFacts?> watch(String id) {
    WeatherSnapshot? previous;
    ForecastFacts? forecast;
    final signals = Stream<void>.multi((events) {
      final dbChanges = db
          .customSelect(
            'SELECT 1',
            readsFrom: {db.weatherSnapshots, db.waterbodyCards},
          )
          .watch()
          .listen((_) => events.add(null), onError: events.addError);
      final timeChanges = _ticks().listen(
        (_) => events.add(null),
        onError: events.addError,
      );
      events.onCancel = () async {
        await Future.wait([dbChanges.cancel(), timeChanges.cancel()]);
      };
    });
    return signals.asyncMap((_) async {
      final point = await _point(id);
      if (point == null) return null;
      unawaited(refresh(point).onError<Object>((_, _) {}));
      final row = await (db.select(
        db.weatherSnapshots,
      )..where((r) => r.kind.equals(_key(point)))).getSingleOrNull();
      if (row == null || !isFresh(row.fetchedAt, _clock())) return null;
      if (row != previous) {
        forecast = ForecastFacts.fromJson(
          jsonDecode(row.payload) as Map<String, Object?>,
        );
        previous = row;
      }
      return forecast;
    }).distinct();
  }

  static bool isFresh(DateTime fetchedAt, DateTime now) =>
      !fetchedAt.isAfter(now) && now.difference(fetchedAt) < cacheLifetime;

  static String _key(GridPoint point) =>
      '$prefix${point.latitude}/${point.longitude}';

  Future<GridPoint?> _point(String id) async {
    final card = await (db.select(
      db.waterbodyCards,
    )..where((r) => r.id.equals(id))).getSingleOrNull();
    Map<String, Object?>? item;
    if (card?.details case final String details) {
      item = jsonDecode(details) as Map<String, Object?>;
    }
    if (item == null) {
      final nearby = await (db.select(
        db.weatherSnapshots,
      )..where((r) => r.kind.equals('nearby_waterbodies'))).getSingleOrNull();
      if (nearby != null) {
        final saved = jsonDecode(nearby.payload) as Map<String, Object?>;
        for (final raw in saved['items'] as List<Object?>? ?? []) {
          if (raw is Map<String, Object?> && raw['id'] == id) {
            item = raw;
            break;
          }
        }
      }
    }
    final centroid = item?['centroid'];
    if (centroid is! Map<String, Object?>) return null;
    final lat = centroid['latitude'];
    final lon = centroid['longitude'];
    if (lat is! num || lon is! num || !lat.isFinite || !lon.isFinite) {
      return null;
    }
    return GridPoint.rounded(lat.toDouble(), lon.toDouble());
  }

  Future<void> refresh(GridPoint point) => _inFlight.putIfAbsent(
    point,
    () => _refresh(point).whenComplete(() {
      unawaited(_inFlight.remove(point));
    }),
  );

  Future<void> _refresh(GridPoint point) async {
    final now = _clock();
    _attempted.removeWhere((_, at) => now.difference(at) > cacheLifetime);
    final row = await (db.select(
      db.weatherSnapshots,
    )..where((r) => r.kind.equals(_key(point)))).getSingleOrNull();
    if (row != null &&
        isFresh(row.fetchedAt, now) &&
        now.difference(row.fetchedAt) < refreshAfter) {
      return;
    }
    final attempted = _attempted[point];
    if (attempted != null &&
        !attempted.isAfter(now) &&
        now.difference(attempted) < retryAfter) {
      return;
    }
    _attempted[point] = now;
    final response = await api.get(
      '/weather/forecast',
      query: {'lat': point.latitude, 'lon': point.longitude},
    );
    final data = response['data']! as Map<String, Object?>;
    final location = data['location'];
    if (location is! Map<String, Object?> ||
        location['latitude'] != point.latitude ||
        location['longitude'] != point.longitude) {
      throw const FormatException(
        'Weather response belongs to another location',
      );
    }
    ForecastFacts.fromJson(data);
    await db
        .into(db.weatherSnapshots)
        .insertOnConflictUpdate(
          WeatherSnapshotsCompanion.insert(
            kind: _key(point),
            latitude: point.latitude,
            longitude: point.longitude,
            payload: jsonEncode(data),
            fetchedAt: now,
          ),
        );
    final table = db.weatherSnapshots;
    final keep = db.selectOnly(table)
      ..addColumns([table.kind])
      ..where(table.kind.like('$prefix%'))
      ..orderBy([OrderingTerm.desc(table.fetchedAt)])
      ..limit(120);
    await (db.delete(
      table,
    )..where((r) => r.kind.like('$prefix%') & r.kind.isNotInQuery(keep))).go();
  }
}

final activityWeatherRepositoryProvider = Provider<ActivityWeatherRepository>(
  (ref) => ActivityWeatherRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
  ),
);
final StreamProviderFamily<ForecastFacts?, String> activityWeatherProvider =
    StreamProvider.autoDispose.family<ForecastFacts?, String>((ref, id) {
      if (ref.watch(favoritesOwnerProvider) == null) return Stream.value(null);
      return ref.watch(activityWeatherRepositoryProvider).watch(id);
    });
