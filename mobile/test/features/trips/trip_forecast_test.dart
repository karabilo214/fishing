import 'package:fishtactix/features/trips/domain/trip_forecast.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> fixture() => {
  'schema_version': 'forecast-window/v1',
  'requested_period': {
    'start_at': '2026-10-24T22:00:00Z',
    'end_at': '2026-10-25T23:00:00Z',
    'timezone': 'Europe/Berlin',
  },
  'horizon': {
    'first_sample_at': '2026-10-24T12:00:00Z',
    'last_sample_at': '2026-10-29T12:00:00Z',
  },
  'collected_at': '2026-10-24T12:00:00Z',
  'hours': [
    {
      'time': '2026-10-25T00:00:00Z',
      'local_time': '2026-10-25T02:00:00+02:00',
      'air_temperature_k': 280.0,
      'sea_level_pressure_pa': null,
      'wind_speed_m_s': 2.0,
      'sources': ['weather'],
    },
    {
      'time': '2026-10-25T01:00:00Z',
      'local_time': '2026-10-25T02:00:00+01:00',
      'air_temperature_k': 281.0,
      'sea_level_pressure_pa': null,
      'wind_speed_m_s': 3.0,
      'sources': ['weather'],
    },
  ],
  'days': [
    {
      'local_date': '2026-10-25',
      'sample_indices': [0, 1],
    },
  ],
  'missing_date_ranges': <Object?>[],
  'providers': [
    {
      'id': 'weather',
      'issued_at': '2026-10-24T11:00:00Z',
      'expires_at': null,
      'attribution': 'Source attribution',
      'licence': 'CC BY 4.0',
      'cadence_seconds': [3600],
    },
  ],
};

void main() {
  test(
    'repeated local DST hour retains distinct instants and source offset',
    () {
      final forecast = TripForecastWindow.fromJson(fixture());
      expect(forecast.days.single.date.iso, '2026-10-25');
      expect(forecast.hours[0].localTime, '2026-10-25T02:00:00+02:00');
      expect(forecast.hours[1].localTime, '2026-10-25T02:00:00+01:00');
      expect(forecast.hours[0].time, isNot(forecast.hours[1].time));
      expect(forecast.providers.single.expiresAt, isNull);
      expect(
        forecast.hours.singleWhere((h) => h.temperatureK == 280).pressurePa,
        isNull,
      );
    },
  );

  test('samples cannot be attached to a wrong destination local date', () {
    final json = fixture();
    json['days'] = [
      {
        'local_date': '2026-10-24',
        'sample_indices': [0, 1],
      },
    ];
    expect(() => TripForecastWindow.fromJson(json), throwsFormatException);
  });

  test('offset mismatch and sample outside requested window are rejected', () {
    final json = fixture();
    final hours = json['hours']! as List<Object?>;
    (hours[0]! as Map<String, Object?>)['local_time'] =
        '2026-10-25T02:00:00+01:00';
    expect(() => TripForecastWindow.fromJson(json), throwsFormatException);
    final other = fixture();
    (other['requested_period']! as Map<String, Object?>)['start_at'] =
        '2026-10-25T00:30:00Z';
    expect(() => TripForecastWindow.fromJson(other), throwsFormatException);
  });

  test('unknown horizon can remain empty with compact missing dates', () {
    final json = fixture();
    json['hours'] = <Object?>[];
    json['days'] = <Object?>[];
    json['missing_date_ranges'] = [
      {
        'local_start_date': '2026-10-25',
        'local_end_exclusive_date': '2026-10-26',
      },
    ];
    final forecast = TripForecastWindow.fromJson(json);
    expect(forecast.hours, isEmpty);
    expect(forecast.missingDates.single.start.iso, '2026-10-25');
  });
}
