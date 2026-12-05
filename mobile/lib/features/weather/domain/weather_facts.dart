/// Weather and astronomy facts for the home screen, parsed from the API
/// responses kept in the local cache. Values stay in SI units; missing
/// values stay null and are shown as "No data".
library;

import 'package:fishtactix/features/weather/domain/weather_alerts.dart';
import 'package:meta/meta.dart' show immutable;

/// A point on the 0.01° grid (~1 km) that leaves the device.
@immutable
class GridPoint {
  const new(this.latitude, this.longitude);

  /// Rounds a precise position before it is stored or sent anywhere.
  factory rounded(double latitude, double longitude) =>
      GridPoint(_round(latitude), _round(longitude));

  final double latitude;
  final double longitude;

  static double _round(double value) => (value * 100).roundToDouble() / 100;

  @override
  bool operator ==(Object other) =>
      other is GridPoint &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(latitude, longitude);
}

/// How pressure changed over the last three hours.
enum PressureTrend { rising, steady, falling }

/// One forecast hour (current conditions).
class WeatherNow {
  const new({
    required this.time,
    required this.airTemperatureK,
    required this.pressurePa,
    required this.windSpeed,
    required this.windGust,
    required this.windDirectionDeg,
    required this.relativeHumidity,
    required this.symbol,
    this.precipitationM,
    this.cloudCover,
    this.thunderProbability,
    this.earlier = false,
  });

  factory fromJson(Map<String, Object?> json) => WeatherNow(
    time: DateTime.parse(json['time']! as String),
    airTemperatureK: _number(json['air_temperature_k']),
    pressurePa: _number(json['sea_level_pressure_pa']),
    windSpeed: _number(json['wind_speed_m_s']),
    windGust: _number(json['wind_gust_m_s']),
    windDirectionDeg: _number(json['wind_direction_deg']),
    relativeHumidity: _number(json['relative_humidity']),
    symbol: json['symbol'] as String?,
    precipitationM: _number(json['precipitation_next_hour_m']),
    cloudCover: _number(json['cloud_cover']),
    thunderProbability: _number(json['thunder_probability']),
    earlier: json['kind'] == 'earlier_forecast',
  );

  final DateTime time;
  final double? airTemperatureK;
  final double? pressurePa;
  final double? windSpeed;
  final double? windGust;
  final double? windDirectionDeg;

  /// Fraction 0–1.
  final double? relativeHumidity;

  /// MET Norway symbol code, e.g. `partlycloudy_day`.
  final String? symbol;

  /// Precipitation in the hour starting at [time], metres.
  final double? precipitationM;
  final double? cloudCover;
  final double? thunderProbability;

  /// A past hour from an earlier forecast, not an observation.
  final bool earlier;
}

/// One local day of the forecast, summarised from its hours.
class ForecastDay {
  const new({
    required this.date,
    required this.minK,
    required this.maxK,
    required this.maxWind,
    required this.maxGust,
    required this.symbol,
    required this.precipitationM,
  });

  /// Local calendar date (time part zero).
  final DateTime date;
  final double? minK;
  final double? maxK;
  final double? maxWind;
  final double? maxGust;

  /// The symbol nearest to midday that has one.
  final String? symbol;

  /// The day's total, only when every hour of it is known; never a guess.
  final double? precipitationM;
}

/// `GET /weather/forecast` as stored locally.
class ForecastFacts {
  const new({
    required this.updatedAt,
    required this.attribution,
    required this.current,
    required this.pressureChange3hPa,
    this.hours = const [],
    this.pressureChangesPa = const {},
  });

  factory fromJson(Map<String, Object?> json) {
    final provider = json['provider']! as Map<String, Object?>;
    final current = json['current'] as Map<String, Object?>?;
    final change = json['pressure_change_pa'] as Map<String, Object?>?;
    return ForecastFacts(
      updatedAt: DateTime.parse(json['updated_at']! as String),
      attribution: provider['attribution']! as String,
      current: current == null ? null : WeatherNow.fromJson(current),
      pressureChange3hPa: _number(change?['3h']),
      pressureChangesPa: {
        for (final hours in [3, 6, 12, 24, 48])
          if (_number(change?['${hours}h']) case final double value)
            hours: value,
      },
      hours: [
        if (json['hours'] case final List<Object?> hours)
          for (final hour in hours)
            if (hour is Map<String, Object?>) WeatherNow.fromJson(hour),
      ],
    );
  }

  final Map<int, double> pressureChangesPa;

  /// Hourly forecast from the current hour on (hourly steps only).
  final List<WeatherNow> hours;

  /// The next [span] of hourly steps, starting with the hour containing [now].
  List<WeatherNow> upcoming(
    DateTime now, {
    Duration span = const Duration(hours: 48),
  }) {
    final from = now.subtract(const Duration(hours: 1));
    final until = now.add(span);
    final future = [
      for (final h in hours)
        if (!h.earlier && h.time.isAfter(from) && h.time.isBefore(until)) h,
    ];
    // Beyond ~2.5 days the provider gives 6-hour steps: keep the hourly run.
    final out = <WeatherNow>[];
    for (final h in future) {
      if (out.isNotEmpty && h.time.difference(out.last.time).inMinutes > 60) {
        break;
      }
      out.add(h);
    }
    return out;
  }

  /// Local days from today, up to [count], summarised from the known hours.
  List<ForecastDay> days(DateTime now, {int count = 7}) {
    final today = DateTime(now.year, now.month, now.day);
    final byDay = <DateTime, List<WeatherNow>>{};
    for (final h in hours) {
      if (h.earlier) {
        continue;
      }
      final local = h.time.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      if (!day.isBefore(today)) {
        (byDay[day] ??= []).add(h);
      }
    }
    final out = <ForecastDay>[];
    for (final day in byDay.keys.toList()..sort()) {
      if (out.length == count) {
        break;
      }
      final list = byDay[day]!;
      double? extreme(double? Function(WeatherNow) of, bool max) {
        final values = [
          for (final h in list)
            if (of(h) case final double v) v,
        ];
        if (values.isEmpty) {
          return null;
        }
        return values.reduce((a, b) => max ? (a > b ? a : b) : (a < b ? a : b));
      }

      String? symbol;
      var best = 99;
      for (final h in list) {
        final distance = (h.time.toLocal().hour - 13).abs();
        if (h.symbol != null && distance < best) {
          best = distance;
          symbol = h.symbol;
        }
      }
      final rain = [for (final h in list) h.precipitationM];
      out.add(
        ForecastDay(
          date: day,
          minK: extreme((h) => h.airTemperatureK, false),
          maxK: extreme((h) => h.airTemperatureK, true),
          maxWind: extreme((h) => h.windSpeed, true),
          maxGust: extreme((h) => h.windGust, true),
          symbol: symbol,
          precipitationM: rain.length == 24 && !rain.contains(null)
              ? rain.fold<double>(0, (a, b) => a + b!)
              : null,
        ),
      );
    }
    return out;
  }

  /// When the provider issued the forecast.
  final DateTime updatedAt;

  /// Required by the provider licence (CC BY 4.0).
  final String attribution;
  final WeatherNow? current;
  final double? pressureChange3hPa;

  /// Below 1 hPa in three hours the pressure counts as steady.
  static const steadyBelowPa = 100.0;

  PressureTrend? get pressureTrend {
    final change = pressureChange3hPa;
    if (change == null) {
      return null;
    }
    if (change.abs() < steadyBelowPa) {
      return PressureTrend.steady;
    }
    return change > 0 ? PressureTrend.rising : PressureTrend.falling;
  }
}

/// Moon phases reported by `GET /astronomy`.
enum MoonPhase {
  newMoon('new_moon'),
  waxingCrescent('waxing_crescent'),
  waxingGibbous('waxing_gibbous'),
  fullMoon('full_moon'),
  waningGibbous('waning_gibbous'),
  waningCrescent('waning_crescent');

  new(this.code);

  final String code;

  static MoonPhase? fromCode(String? code) {
    for (final phase in values) {
      if (phase.code == code) {
        return phase;
      }
    }
    return null;
  }
}

/// `GET /astronomy` for one day as stored locally.
class AstronomyFacts {
  const new({
    required this.date,
    required this.sunrise,
    required this.sunset,
    required this.moonPhase,
    required this.moonIlluminated,
    required this.method,
  });

  factory fromJson(Map<String, Object?> json) => AstronomyFacts(
    date: json['date']! as String,
    sunrise: _time(json['sunrise']),
    sunset: _time(json['sunset']),
    moonPhase: MoonPhase.fromCode(json['moon_phase'] as String?),
    moonIlluminated: _number(json['moon_illuminated_fraction']),
    method: json['method'] as String?,
  );

  /// Local calendar date, YYYY-MM-DD.
  final String date;

  /// Null during polar day or night.
  final DateTime? sunrise;
  final DateTime? sunset;
  final MoonPhase? moonPhase;

  /// Fraction 0–1.
  final double? moonIlluminated;

  /// How it was calculated (a local mathematical approximation).
  final String? method;
}

/// What the home screen shows, with the age of every part.
class WeatherFacts {
  const new({
    required this.point,
    this.forecast,
    this.forecastFetchedAt,
    this.astronomy,
    this.alerts,
    this.alertsFetchedAt,
  });

  final GridPoint point;
  final ForecastFacts? forecast;

  /// When this device last received the forecast.
  final DateTime? forecastFetchedAt;
  final AstronomyFacts? astronomy;

  /// Official warnings at [point]; null until first received.
  final AlertsFacts? alerts;
  final DateTime? alertsFetchedAt;

  /// Older than this the forecast is marked as outdated.
  static const staleAfter = Duration(hours: 3);

  bool isStale(DateTime now) {
    final fetched = forecastFetchedAt;
    return fetched == null || now.difference(fetched) > staleAfter;
  }
}

double? _number(Object? value) => value is num ? value.toDouble() : null;

DateTime? _time(Object? value) =>
    value is String ? DateTime.parse(value) : null;
