import 'dart:convert' as convert;

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/network/fake_adapter.dart';
import '../weather/weather_fixtures.dart';

void main() {
  test(
    'weather caches are waterbody-specific and survive offline access',
    () async {
      final now = DateTime.utc(2026, 11, 30, 13, 30);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.weatherSnapshots)
          .insert(
            WeatherSnapshotsCompanion.insert(
              kind: 'nearby_waterbodies',
              latitude: 61,
              longitude: 24,
              payload: convert.jsonEncode({
                'items': [
                  {
                    'id': 'one',
                    'centroid': {'latitude': 61.0, 'longitude': 24.0},
                  },
                  {
                    'id': 'two',
                    'centroid': {'latitude': 62.0, 'longitude': 25.0},
                  },
                ],
              }),
              fetchedAt: now,
            ),
          );
      final adapter = FakeAdapter()
        ..on('GET', '/weather/forecast', (request) {
          final data = forecastData();
          data['location'] = {
            'latitude': request.queryParameters['lat'],
            'longitude': request.queryParameters['lon'],
          };
          final current = data['current']! as Map<String, Object?>;
          current['wind_speed_m_s'] = request.queryParameters['lat'] == 61.0
              ? 2.0
              : 7.0;
          return json(200, {'data': data});
        });
      final api = ApiClient(
        Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
          ..httpClientAdapter = adapter,
      );
      final repo = ActivityWeatherRepository(db, api, clock: () => now);
      await repo.refresh(const GridPoint(61, 24));
      await repo.refresh(const GridPoint(62, 25));
      final first = await repo.watch('one').first;
      final second = await repo.watch('two').first;
      expect(activityWeatherFacts(first, now)['wind_speed'], 2);
      expect(activityWeatherFacts(second, now)['wind_speed'], 7);
      expect(activityWeatherFacts(first, now)['sea_level_pressure'], 102310);
      final offline = ActivityWeatherRepository(
        db,
        ApiClient(Dio()..httpClientAdapter = FakeAdapter()),
        clock: () => now,
      );
      expect(
        activityWeatherFacts(
          await offline.watch('two').first,
          now,
        )['wind_speed'],
        7,
      );
      expect(adapter.requests.length, 2);
      expect(await repo.watch('unknown').first, isNull);
    },
  );
  test(
    'missing precipitation and hours outside the target are not zero rain',
    () {
      final data = forecastData();
      data['current'] = <String, Object?>{
        ...data['current']! as Map<String, Object?>,
        'precipitation_next_hour_m': null,
      };
      final forecast = ForecastFacts.fromJson(data);
      final now = DateTime.utc(2026, 11, 30, 13, 30);
      expect(
        activityWeatherFacts(forecast, now).containsKey('precipitation'),
        isFalse,
      );
      expect(
        activityWeatherFacts(forecast, now.add(const Duration(hours: 2))),
        isEmpty,
      );
      expect(
        activityWeatherProvenance(forecast, now)['wind_speed'],
        containsPair('unit', 'm/s'),
      );
    },
  );
}
