import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/weather/domain/weather_alerts.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keeps the local copy of weather and astronomy facts (Offline First: the
/// UI reads only this copy).
///
/// The provider's terms ask to reuse responses: the forecast is fetched
/// again only when it is older than [refreshAfter] or the grid point moved,
/// and astronomy once per local day and point.
class WeatherRepository {
  const new(this._db, this._api, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final ApiClient _api;
  final DateTime Function() _clock;

  static const refreshAfter = Duration(minutes: 30);

  /// Our server re-reads the official feeds every 10 minutes.
  static const alertsRefreshAfter = Duration(minutes: 10);
  static const _forecast = 'forecast';
  static const _astronomy = 'astronomy';
  static const _alerts = 'alerts';

  Stream<WeatherFacts?> watch() =>
      _db.select(_db.weatherSnapshots).watch().map(_facts);

  /// Fetches what is missing or outdated. A failed forecast request throws
  /// an `AppFailure` and leaves the previous copy in place.
  Future<void> refresh(GridPoint point, {bool force = false}) async {
    final rows = {
      for (final row in await _db.select(_db.weatherSnapshots).get())
        row.kind: row,
    };
    final now = _clock();
    final today = _date(now);

    final forecast = rows[_forecast];
    if (force ||
        forecast == null ||
        !_samePoint(forecast, point) ||
        now.difference(forecast.fetchedAt) > refreshAfter) {
      final data = await _api.get('/weather/forecast', query: _query(point));
      await _save(_forecast, point, data['data'], now);
    }

    final alerts = rows[_alerts];
    if (force ||
        alerts == null ||
        !_samePoint(alerts, point) ||
        now.difference(alerts.fetchedAt) > alertsRefreshAfter) {
      // The whole response: the warnings and who is responsible for the point.
      final data = await _api.get('/weather/alerts', query: _query(point));
      await _save(_alerts, point, data, now);
    }

    final astronomy = rows[_astronomy];
    if (astronomy == null ||
        !_samePoint(astronomy, point) ||
        (jsonDecode(astronomy.payload) as Map<String, Object?>)['date'] !=
            today) {
      final data = await _api.get(
        '/astronomy',
        query: _query(point, {'date': today}),
      );
      await _save(_astronomy, point, data['data'], now);
    }
  }

  Map<String, Object?> _query(GridPoint point, [Map<String, Object?>? more]) =>
      {'lat': point.latitude, 'lon': point.longitude, ...?more};

  Future<void> _save(
    String kind,
    GridPoint point,
    Object? data,
    DateTime now,
  ) async {
    if (data is! Map<String, Object?>) {
      throw const FormatException('Weather response without data.');
    }
    await _db
        .into(_db.weatherSnapshots)
        .insertOnConflictUpdate(
          WeatherSnapshotsCompanion.insert(
            kind: kind,
            latitude: point.latitude,
            longitude: point.longitude,
            payload: jsonEncode(data),
            fetchedAt: now,
          ),
        );
  }

  static bool _samePoint(WeatherSnapshot row, GridPoint point) =>
      GridPoint(row.latitude, row.longitude) == point;

  static String _date(DateTime local) =>
      '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';

  static WeatherFacts? _facts(List<WeatherSnapshot> rows) {
    final byKind = {for (final row in rows) row.kind: row};
    final forecast = byKind[_forecast];
    final astronomy = byKind[_astronomy];
    final anchor = forecast ?? astronomy;
    if (anchor == null) {
      return null;
    }
    final point = GridPoint(anchor.latitude, anchor.longitude);
    // Facts of another place are never mixed into this one.
    final sameAstronomy = astronomy != null && _samePoint(astronomy, point);
    final alerts = byKind[_alerts];
    final sameAlerts = alerts != null && _samePoint(alerts, point);
    return WeatherFacts(
      point: point,
      forecast: forecast == null
          ? null
          : ForecastFacts.fromJson(
              jsonDecode(forecast.payload) as Map<String, Object?>,
            ),
      forecastFetchedAt: forecast?.fetchedAt,
      astronomy: sameAstronomy
          ? AstronomyFacts.fromJson(
              jsonDecode(astronomy.payload) as Map<String, Object?>,
            )
          : null,
      alerts: sameAlerts
          ? AlertsFacts.fromJson(
              jsonDecode(alerts.payload) as Map<String, Object?>,
            )
          : null,
      alertsFetchedAt: sameAlerts ? alerts.fetchedAt : null,
    );
  }
}

final weatherRepositoryProvider = Provider<WeatherRepository>(
  (ref) => WeatherRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
  ),
);
