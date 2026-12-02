import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:flutter/foundation.dart' show immutable;

@immutable
class TripForecastWindow {
  const new _({
    required this.timezone,
    required this.start,
    required this.end,
    required this.collectedAt,
    required this.firstSampleAt,
    required this.lastSampleAt,
    required this.hours,
    required this.days,
    required this.missingDates,
    required this.providers,
  });

  factory fromJson(Map<String, Object?> json) {
    try {
      if (json['schema_version'] != 'forecast-window/v1') {
        throw const FormatException();
      }
      final period = json['requested_period']! as Map<String, Object?>;
      final start = tripInstant(period['start_at']);
      final end = tripInstant(period['end_at']);
      final timezone = period['timezone']! as String;
      if (!start.isBefore(end) || timezone.isEmpty) {
        throw const FormatException();
      }
      final hours = [
        for (final item in json['hours']! as List<Object?>)
          TripForecastSample.fromJson(item! as Map<String, Object?>),
      ];
      DateTime? previous;
      for (final hour in hours) {
        if (hour.time.isBefore(start) ||
            !hour.time.isBefore(end) ||
            (previous != null && !hour.time.isAfter(previous))) {
          throw const FormatException();
        }
        previous = hour.time;
      }
      final days = <TripForecastDay>[];
      final used = <int>{};
      for (final item in json['days']! as List<Object?>) {
        final day = item! as Map<String, Object?>;
        final date = TripLocalDate.parse(day['local_date']! as String);
        final samples = <TripForecastSample>[];
        for (final value in day['sample_indices']! as List<Object?>) {
          if (value is! int ||
              value < 0 ||
              value >= hours.length ||
              !used.add(value)) {
            throw const FormatException();
          }
          final hour = hours[value];
          if (hour.localTime.substring(0, 10) != date.iso) {
            throw const FormatException();
          }
          samples.add(hour);
        }
        if (samples.isEmpty) throw const FormatException();
        days.add(
          TripForecastDay(date: date, samples: List.unmodifiable(samples)),
        );
      }
      if (used.length != hours.length) throw const FormatException();
      final missing = [
        for (final item in json['missing_date_ranges']! as List<Object?>)
          TripLocalDateRange(
            start: TripLocalDate.parse(
              (item! as Map<String, Object?>)['local_start_date']! as String,
            ),
            endExclusive: TripLocalDate.parse(
              (item as Map<String, Object?>)['local_end_exclusive_date']!
                  as String,
            ),
          ),
      ];
      final providers = [
        for (final item in json['providers']! as List<Object?>)
          TripForecastProvider.fromJson(item! as Map<String, Object?>),
      ];
      return TripForecastWindow._(
        timezone: timezone,
        start: start,
        end: end,
        collectedAt: tripInstant(json['collected_at']),
        firstSampleAt: _horizon(json, 'first_sample_at'),
        lastSampleAt: _horizon(json, 'last_sample_at'),
        hours: List.unmodifiable(hours),
        days: List.unmodifiable(days),
        missingDates: List.unmodifiable(missing),
        providers: List.unmodifiable(providers),
      );
    } on Object {
      throw const FormatException('Invalid trip forecast.');
    }
  }
  static DateTime? _horizon(Map<String, Object?> json, String field) {
    final horizon = json['horizon']! as Map<String, Object?>;
    return horizon[field] == null ? null : tripInstant(horizon[field]);
  }

  final DateTime? firstSampleAt;
  final DateTime? lastSampleAt;
  final String timezone;
  final DateTime start;
  final DateTime end;
  final DateTime collectedAt;
  final List<TripForecastSample> hours;
  final List<TripForecastDay> days;
  final List<TripLocalDateRange> missingDates;
  final List<TripForecastProvider> providers;
}

@immutable
class TripForecastDay {
  const new({required this.date, required this.samples});
  final TripLocalDate date;
  final List<TripForecastSample> samples;
}

@immutable
class TripForecastSample {
  const new _({
    required this.time,
    required this.localTime,
    required this.sources,
    this.temperatureK,
    this.pressurePa,
    this.windSpeedMps,
  });
  factory fromJson(Map<String, Object?> json) {
    final time = tripInstant(json['time']);
    final local = json['local_time']! as String;
    if (!RegExp(
          r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$',
        ).hasMatch(local) ||
        DateTime.parse(local).toUtc() != time) {
      throw const FormatException();
    }
    double? number(String field) {
      final value = json[field];
      if (value == null) return null;
      if (value is! num || !value.isFinite) throw const FormatException();
      return value.toDouble();
    }

    return TripForecastSample._(
      time: time,
      localTime: local,
      temperatureK: number('air_temperature_k'),
      pressurePa: number('sea_level_pressure_pa'),
      windSpeedMps: number('wind_speed_m_s'),
      sources: List.unmodifiable(
        (json['sources']! as List<Object?>).cast<String>(),
      ),
    );
  }
  final DateTime time;

  /// Source-provided local representation includes the DST offset.
  final String localTime;
  final double? temperatureK;
  final double? pressurePa;
  final double? windSpeedMps;
  final List<String> sources;
}

@immutable
class TripForecastProvider {
  const new _({
    required this.id,
    required this.issuedAt,
    required this.expiresAt,
    required this.attribution,
    required this.licence,
    required this.cadenceSeconds,
  });
  factory fromJson(Map<String, Object?> json) {
    final cadence = (json['cadence_seconds']! as List<Object?>).cast<int>();
    if (cadence.any((seconds) => seconds <= 0)) throw const FormatException();
    return TripForecastProvider._(
      id: json['id']! as String,
      issuedAt: tripInstant(json['issued_at']),
      expiresAt: json['expires_at'] == null
          ? null
          : tripInstant(json['expires_at']),
      attribution: json['attribution']! as String,
      licence: json['licence']! as String,
      cadenceSeconds: List.unmodifiable(cadence),
    );
  }
  final String id;
  final String attribution;
  final String licence;
  final DateTime issuedAt;
  final DateTime? expiresAt;
  final List<int> cadenceSeconds;
}
