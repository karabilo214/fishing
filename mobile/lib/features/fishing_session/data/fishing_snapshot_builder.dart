import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';

/// Reads existing local facts only. Cached forecasts never become observations.
class FishingSnapshotBuilder {
  const new(this.db);
  final AppDatabase db;
  static FishingConditionSnapshot missing(
    String reason, {
    Map<String, Object?>? scope,
  }) =>
      FishingConditionSnapshot(status: 'no_data', reason: reason, scope: scope);
  Map<String, Object?> object(String raw) {
    final value = jsonDecode(raw);
    if (value is! Map<String, Object?>) {
      throw const FormatException('Invalid cached facts.');
    }
    return value;
  }

  ({Map<String, Object?> sample, WeatherNow hour})? _sample(
    Map<String, Object?> forecast,
    DateTime now,
  ) {
    final raw = forecast['hours'];
    final hours = <({Map<String, Object?> sample, WeatherNow hour})>[];
    if (raw is List<Object?>) {
      for (final item in raw) {
        if (item is Map<String, Object?>) {
          final hour = WeatherNow.fromJson(item);
          if (hour.time.isUtc) hours.add((sample: item, hour: hour));
        }
      }
    }
    hours.sort((a, b) => a.hour.time.compareTo(b.hour.time));
    for (var i = 0; i + 1 < hours.length; i++) {
      final candidate = hours[i];
      final next = hours[i + 1];
      if (!candidate.hour.earlier &&
          next.hour.time.difference(candidate.hour.time) ==
              const Duration(hours: 1) &&
          !now.isBefore(candidate.hour.time) &&
          now.isBefore(next.hour.time)) {
        return candidate;
      }
    }
    final current = forecast['current'];
    if (hours.isEmpty && current is Map<String, Object?>) {
      final hour = WeatherNow.fromJson(current);
      if (hour.time.isUtc &&
          !hour.earlier &&
          !now.isBefore(hour.time) &&
          now.isBefore(hour.time.add(const Duration(hours: 1)))) {
        return (sample: current, hour: hour);
      }
    }
    return null;
  }

  Future<FishingInitialSnapshot> capture(
    String owner,
    FishingStartInput input,
    DateTime now,
  ) async {
    final sections = {
      for (final key in FishingInitialSnapshot.keys) key: missing('not_cached'),
    };
    var card = input.waterbodyId == null
        ? null
        : await (db.select(
            db.waterbodyCards,
          )..where((r) => r.id.equals(input.waterbodyId!))).getSingleOrNull();
    GridPoint? anchor;
    if (card?.details != null) {
      try {
        final raw = object(card!.details!);
        if (raw.containsKey('id') && raw['id'] != card.id) {
          card = null;
          throw const FormatException('Cached waterbody identity mismatch.');
        }
        final details = WaterbodyDetails.fromJson(raw);
        anchor = GridPoint.rounded(
          details.centroidLatitude,
          details.centroidLongitude,
        );
      } on Object {
        /* Invalid local metadata is not a location. */
      }
    }
    final point = input.section ?? input.point ?? anchor;
    final scope = <String, Object?>{
      'waterbody_id': input.waterbodyId,
      'point': point == null
          ? null
          : {
              'latitude': point.latitude,
              'longitude': point.longitude,
              'precision': 'grid_0.01_degree',
            },
    };
    final rows = await db.select(db.weatherSnapshots).get();
    Map<String, Object?>? forecast;
    DateTime? weatherFetchedAt;
    if (point != null) {
      final matching =
          rows
              .where(
                (r) =>
                    (r.kind == 'forecast' ||
                        r.kind ==
                            'river-weather/${point.latitude}/${point.longitude}') &&
                    r.latitude == point.latitude &&
                    r.longitude == point.longitude &&
                    !r.fetchedAt.isAfter(now),
              )
              .toList()
            ..sort((a, b) => b.fetchedAt.compareTo(a.fetchedAt));
      if (matching.isNotEmpty) {
        try {
          forecast = object(matching.first.payload);
          weatherFetchedAt = matching.first.fetchedAt;
        } on Object {
          sections['weather'] = missing('invalid_cache', scope: scope);
        }
      }
      if (forecast == null &&
          card?.weather != null &&
          anchor == point &&
          card?.weatherFetchedAt != null &&
          !card!.weatherFetchedAt!.isAfter(now)) {
        try {
          forecast = object(card.weather!);
          weatherFetchedAt = card.weatherFetchedAt;
        } on Object {
          sections['weather'] = missing('invalid_cache', scope: scope);
        }
      }
    }
    if (point == null) {
      sections['weather'] = missing('location_unknown');
      sections['pressure'] = missing('location_unknown');
      sections['moon'] = missing('location_unknown');
    } else if (forecast != null) {
      try {
        final sourcePoint = forecast['location'];
        if (sourcePoint is Map<String, Object?>) {
          final lat = sourcePoint['latitude'];
          final lon = sourcePoint['longitude'];
          if (lat is! num ||
              lon is! num ||
              !lat.isFinite ||
              !lon.isFinite ||
              GridPoint.rounded(lat.toDouble(), lon.toDouble()) != point) {
            throw const FormatException('Cached forecast context mismatch.');
          }
        }
        final parsed = ForecastFacts.fromJson(forecast);
        final selected = _sample(forecast, now);
        final sample = selected?.sample;
        final current = selected?.hour;
        // Keep the selected source hour, without interpolation or a gap fill.
        if (!parsed.updatedAt.isUtc ||
            parsed.updatedAt.isAfter(now) ||
            current == null ||
            current.earlier ||
            !current.time.isUtc ||
            now.isBefore(current.time) ||
            !now.isBefore(current.time.add(const Duration(hours: 1)))) {
          sections['weather'] = missing('outside_sample_time', scope: scope);
          sections['pressure'] = missing('outside_sample_time', scope: scope);
        } else if (sample is Map<String, Object?>) {
          sections['weather'] = FishingConditionSnapshot(
            status: 'cached',
            cachedAt: weatherFetchedAt,
            scope: scope,
            data: {'kind': 'forecast', 'forecast': forecast, 'sample': sample},
          );
          final pressure = current.pressurePa;
          sections['pressure'] = pressure == null || !pressure.isFinite
              ? missing('value_unknown', scope: scope)
              : FishingConditionSnapshot(
                  status: 'cached',
                  cachedAt: weatherFetchedAt,
                  scope: scope,
                  data: {
                    'kind': 'forecast',
                    'value_pa': pressure,
                    'time': sample['time'],
                    'provider': forecast['provider'],
                    'updated_at': forecast['updated_at'],
                  },
                );
        }
      } on Object {
        sections['weather'] = missing('invalid_cache', scope: scope);
        sections['pressure'] = missing('invalid_cache', scope: scope);
      }
    }
    if (point != null) {
      final astronomy = rows
          .where(
            (r) =>
                r.kind == 'astronomy' &&
                r.latitude == point.latitude &&
                r.longitude == point.longitude &&
                !r.fetchedAt.isAfter(now),
          )
          .firstOrNull;
      if (astronomy != null) {
        try {
          final payload = object(astronomy.payload);
          final parsed = AstronomyFacts.fromJson(payload);
          if (parsed.date != RecommendationScope.day(now.toUtc())) {
            sections['moon'] = missing('outside_calendar_date', scope: scope);
          } else if (parsed.moonPhase == null &&
              parsed.moonIlluminated == null) {
            sections['moon'] = missing('value_unknown', scope: scope);
          } else {
            sections['moon'] = FishingConditionSnapshot(
              status: 'cached',
              data: payload,
              cachedAt: astronomy.fetchedAt,
              scope: {
                ...scope,
                'calendar_basis': 'source_utc_calendar_date',
                'calculation_reference': 'source_utc_noon',
              },
            );
          }
        } on Object {
          sections['moon'] = missing('invalid_cache', scope: scope);
        }
      }
    }
    if (card != null && !card.fetchedAt.isAfter(now)) {
      try {
        final raw = object(card.depths);
        final parsed = WaterbodyDepths.fromJson(raw);
        sections['depths'] = parsed.mode == DepthMode.none
            ? missing('source_unavailable', scope: {'waterbody_id': card.id})
            : FishingConditionSnapshot(
                status: 'cached',
                data: raw,
                cachedAt: card.fetchedAt,
                scope: {
                  'waterbody_id': card.id,
                  'kind': 'waterbody_depths_not_point_measurement',
                },
              );
      } on Object {
        sections['depths'] = missing('invalid_cache');
      }
    }
    if (input.waterbodyId != null &&
        input.timezone != null &&
        input.language != null) {
      final recScope = RecommendationScope(
        userId: owner,
        waterbodyId: input.waterbodyId!,
        date: RecommendationScope.day(now.toLocal()),
        timezone: input.timezone!,
        language: input.language!,
      );
      final row =
          await (db.select(db.recommendationSnapshots)..where(
                (r) => r.userId.equals(owner) & r.scopeKey.equals(recScope.key),
              ))
              .getSingleOrNull();
      if (row?.payload != null) {
        try {
          final raw = object(row!.payload!);
          final answer = RecommendationAnswer.fromJson(raw);
          final until = answer.effectiveUntil;
          if (!row.isCurrent ||
              row.checkedAt.isAfter(now) ||
              answer.checkedAt.isAfter(now) ||
              until == null ||
              !now.isBefore(until)) {
            sections['recommendation'] = missing('not_current');
          } else {
            sections['recommendation'] = FishingConditionSnapshot(
              status: 'cached',
              data: raw,
              cachedAt: row.checkedAt,
              scope: {
                'waterbody_id': input.waterbodyId,
                'date': recScope.date,
                'timezone': recScope.timezone,
                'language': recScope.language,
                'kind': 'waterbody_recommendation',
              },
            );
          }
        } on Object {
          sections['recommendation'] = missing('invalid_cache');
        }
      }
    } else {
      sections['recommendation'] = missing('scope_unknown');
    }
    return FishingInitialSnapshot(capturedAt: now, sections: sections);
  }
}
