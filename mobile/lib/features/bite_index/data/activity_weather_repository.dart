import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

/// Waterbody weather, with no substitution from another phone location.
class ActivityWeatherRepository {
  new(this.db, this.api, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final AppDatabase db;
  final ApiClient api;
  final DateTime Function() _clock;
  final _inFlight = <GridPoint>{};
  final _attempted = <GridPoint, DateTime>{};
  static const prefix = 'activity-weather/';

  Stream<ForecastFacts?> watch(String id) => db
      .customSelect(
        'SELECT COUNT(*) FROM weather_snapshots',
        readsFrom: {db.weatherSnapshots, db.waterbodyCards},
      )
      .watch()
      .asyncMap((_) async {
        final point = await _point(id);
        if (point == null) return null;
        unawaited(refresh(point).onError<Object>((_, _) {}));
        final row = await (db.select(
          db.weatherSnapshots,
        )..where((r) => r.kind.equals(_key(point)))).getSingleOrNull();
        if (row == null ||
            _clock().difference(row.fetchedAt) > const Duration(hours: 1)) {
          return null;
        }
        return ForecastFacts.fromJson(
          jsonDecode(row.payload) as Map<String, Object?>,
        );
      });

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

  Future<void> refresh(GridPoint point) async {
    if (!_inFlight.add(point)) return;
    try {
      final now = _clock();
      _attempted.removeWhere(
        (_, at) => now.difference(at) > const Duration(hours: 1),
      );
      final row = await (db.select(
        db.weatherSnapshots,
      )..where((r) => r.kind.equals(_key(point)))).getSingleOrNull();
      if (row != null &&
          now.difference(row.fetchedAt) < const Duration(minutes: 30)) {
        return;
      }
      final attempted = _attempted[point];
      if (attempted != null &&
          now.difference(attempted) < const Duration(minutes: 5)) {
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
      await (db.delete(table)
            ..where((r) => r.kind.like('$prefix%') & r.kind.isNotInQuery(keep)))
          .go();
    } finally {
      _inFlight.remove(point);
    }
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

/// Exact forecast hour in SI units; absent data remains unknown.
Map<String, Object?> activityWeatherFacts(
  ForecastFacts? forecast,
  DateTime target,
) {
  if (forecast == null ||
      (target.difference(forecast.updatedAt) > const Duration(hours: 24) ||
          forecast.updatedAt.isAfter(target.add(const Duration(minutes: 5))))) {
    return const {};
  }
  WeatherNow? hour;
  for (final item in forecast.hours) {
    if (!target.isBefore(item.time) &&
        target.isBefore(item.time.add(const Duration(hours: 1)))) {
      hour = item;
      break;
    }
  }
  final current = forecast.current;
  if (hour == null &&
      current != null &&
      !target.isBefore(current.time) &&
      target.isBefore(current.time.add(const Duration(hours: 1)))) {
    hour = current;
  }
  if (hour == null) return const {};
  return {
    if (hour.pressurePa != null) 'sea_level_pressure': hour.pressurePa,
    if (hour.windSpeed != null) 'wind_speed': hour.windSpeed,
    if (hour.relativeHumidity != null)
      'relative_humidity': hour.relativeHumidity,
    if (hour.precipitationM != null) 'precipitation': hour.precipitationM,
  };
}

Map<String, Object?> activityWeatherProvenance(
  ForecastFacts? forecast,
  DateTime target,
) => {
  for (final field in activityWeatherFacts(forecast, target).keys)
    field: {
      'source': 'weather_forecast',
      'attribution': forecast!.attribution,
      'updated_at': forecast.updatedAt.toUtc().toIso8601String(),
      'valid_at': target.toUtc().toIso8601String(),
      'unit': const {
        'sea_level_pressure': 'Pa',
        'wind_speed': 'm/s',
        'relative_humidity': '1',
        'precipitation': 'm',
      }[field],
    },
};
