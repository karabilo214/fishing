import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> hour(
  DateTime time, {
  double t = 280,
  double wind = 3,
  double? rain = 0,
  String? symbol = 'cloudy',
  String kind = 'forecast',
}) => {
  'time': time.toUtc().toIso8601String(),
  'kind': kind,
  'air_temperature_k': t,
  'sea_level_pressure_pa': 101300,
  'wind_speed_m_s': wind,
  'wind_gust_m_s': wind + 2,
  'wind_direction_deg': 200,
  'relative_humidity': 0.8,
  'precipitation_next_hour_m': rain,
  'symbol': symbol,
};

ForecastFacts facts(List<Map<String, Object?>> hours) =>
    ForecastFacts.fromJson({
      'provider': {'attribution': 'Weather data from MET Norway'},
      'updated_at': '2026-12-01T06:00:00Z',
      'current': null,
      'pressure_change_pa': null,
      'hours': hours,
    });

void main() {
  // Local time throughout: the test runs in the machine's zone.
  final start = DateTime(2026, 12, 2);

  test(
    'the hourly strip starts at the current hour and stops at 6-hour steps',
    () {
      final f = facts([
        hour(start.add(const Duration(hours: 7)), kind: 'earlier_forecast'),
        for (var h = 8; h < 70; h++) hour(start.add(Duration(hours: h))),
        hour(start.add(const Duration(hours: 76))),
      ]);
      final now = start.add(const Duration(hours: 9, minutes: 20));
      final strip = f.upcoming(now);
      expect(strip.first.time.toLocal(), start.add(const Duration(hours: 9)));
      expect(strip.length, 49);
      expect(strip.every((h) => !h.earlier), isTrue);
    },
  );

  test(
    'days take extremes and sum precipitation only when every hour is known',
    () {
      final f = facts([
        for (var h = 0; h < 24; h++)
          hour(
            start.add(Duration(hours: h)),
            t: 270.0 + h,
            wind: h == 15 ? 9 : 3,
            rain: 0.0005,
            symbol: h == 13 ? 'rain' : 'cloudy',
          ),
        for (var h = 24; h < 48; h += 6)
          hour(start.add(Duration(hours: h)), rain: null),
      ]);
      final days = f.days(start.add(const Duration(hours: 10)));
      expect(days, hasLength(2));
      expect(days.first.date, start);
      expect(days.first.minK, 270);
      expect(days.first.maxK, 293);
      expect(days.first.maxWind, 9);
      expect(days.first.symbol, 'rain');
      expect(days.first.precipitationM, closeTo(0.012, 1e-9));
      // Four 6-hour steps: the day's total is unknown, not zero.
      expect(days.last.precipitationM, isNull);
      expect(days.last.maxK, 280);
    },
  );

  test('an older stored copy without hours still reads', () {
    final f = ForecastFacts.fromJson({
      'provider': {'attribution': 'x'},
      'updated_at': '2026-12-01T06:00:00Z',
      'current': null,
      'pressure_change_pa': null,
    });
    expect(f.hours, isEmpty);
    expect(f.days(start), isEmpty);
  });
}
