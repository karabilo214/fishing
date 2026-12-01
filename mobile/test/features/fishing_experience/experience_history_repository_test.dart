import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/fishing_experience/data/experience_history_repository.dart';
import 'package:fishtactix/features/fishing_experience/domain/experience_events.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'persists forecast history by section without overwriting elapsed hours',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repository = ExperienceHistoryRepository(db);
      final now = DateTime.utc(2026, 7, 10, 12);
      ForecastFacts forecast(DateTime issued, double rain) => ForecastFacts(
        updatedAt: issued,
        attribution: 'weather-provider',
        current: null,
        pressureChange3hPa: null,
        hours: [
          WeatherNow(
            time: now,
            airTemperatureK: 304.15,
            precipitationM: rain,
            pressurePa: null,
            windSpeed: null,
            windGust: null,
            windDirectionDeg: null,
            relativeHumidity: null,
            symbol: null,
          ),
        ],
      );
      ExperienceHistoryQuery query(
        double latitude,
        DateTime at,
        ForecastFacts? value,
      ) => (
        id: 'river',
        latitude: latitude,
        longitude: 25.0,
        forecast: value,
        now: at,
        policy: const {},
      );
      await repository.capture(query(61, now, forecast(now, .001)));
      await repository.capture(query(62, now, forecast(now, 0)));
      final later = now.add(const Duration(hours: 1));
      await repository.capture(query(61, later, forecast(later, 0)));
      final saved =
          await (db.select(db.syncState)..where(
                (r) => r.key.equals(
                  ExperienceHistoryRepository.key('river', 61, 25),
                ),
              ))
              .getSingle();
      final rows = (jsonDecode(saved.value) as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(rows, hasLength(1));
      expect(rows.single['precipitation_m'], .001);
      expect(rows.single['source_kind'], 'saved_forecast_interval');
      expect(rows.single, isNot(contains('water_temperature_k')));
      final package = jsonDecode(
        File('assets/models/fishing_experience.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final policy = package['engineering_thresholds']! as Map<String, Object?>;
      final result = ExperienceEvents.derive(
        rows: rows,
        now: later,
        policy: policy,
      );
      expect(
        (result['facts']! as Map<String, Object?>)['rain_duration_hours'],
        1,
      );
      expect(
        (result['facts']! as Map<String, Object?>)['preceding_hot_days'],
        isNull,
      );
      final other =
          await (db.select(db.syncState)..where(
                (r) => r.key.equals(
                  ExperienceHistoryRepository.key('river', 62, 25),
                ),
              ))
              .getSingle();
      expect(
        (jsonDecode(other.value) as List<Object?>).single,
        containsPair('precipitation_m', 0),
      );
    },
  );
}
