import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_activity_provider.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/hydrology/domain/surface_temperature.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/waterbody_card.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/fake_adapter.dart';

Map<String, Object?> temperatureJson({double? value = 290.15}) => {
  'schema': 'surface-temperature/v1',
  'layer': 'surface_mixed',
  'method': 'modelled',
  'experimental': true,
  'date': '2025-07-01',
  'model_version': 'surface-temperature-rolling/v1:fixture',
  'temperature_k': value,
  'reason': value == null ? 'missing_forcing' : null,
  'range_k': value == null ? null : {'lower': value - 3, 'upper': value + 3},
  'validation': {'validated_for_this_waterbody': false},
};

void main() {
  test('river section cache and provenance stay separate', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final now = DateTime.utc(2025, 7, 1, 12);
    await db
        .into(db.weatherSnapshots)
        .insert(
          WeatherSnapshotsCompanion.insert(
            kind: 'nearby_waterbodies',
            latitude: 61,
            longitude: 25,
            payload: jsonEncode({
              'items': [
                {
                  'id': 'river',
                  'kind': 'river',
                  'centroid': {'latitude': 61, 'longitude': 25},
                },
              ],
            }),
            fetchedAt: now,
          ),
        );
    final adapter = FakeAdapter()
      ..on(
        'GET',
        '/hydrology/water-temperature',
        (request) => json(200, {
          'data': {
            ...temperatureJson(
              value: (request.queryParameters['lat'] as num).toDouble() + 230,
            ),
            'model_kind': 'river_weather_response',
          },
        }),
      );
    final api = ApiClient(
      Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
    final repository = SurfaceTemperatureRepository(db, api, clock: () => now);
    const a = (id: 'river', latitude: 61.0, longitude: 25.0);
    const b = (id: 'river', latitude: 62.0, longitude: 26.0);
    await Future.wait([
      repository.refresh('river', point: a),
      repository.refresh('river', point: b),
    ]);
    expect(adapter.requests, hasLength(2));
    final reopened = SurfaceTemperatureRepository(db, api, clock: () => now);
    final first = (await reopened.watch('river', point: a).first)!;
    final second = (await reopened.watch('river', point: b).first)!;
    expect(first.valueAt(now), 291);
    expect(second.valueAt(now), 292);
    expect(first.provenance['selected_point'], {
      'latitude': 61.0,
      'longitude': 25.0,
    });
    expect(first.sourceCredits, contains('USGS'));
    expect(first.valueAt(now.add(const Duration(days: 1))), isNull);
    await reopened.refresh('river', point: a);
    expect(adapter.requests, hasLength(2));
  });

  test('a temporary provider failure keeps a current saved estimate', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var now = DateTime.utc(2025, 7, 1, 12);
    var available = true;
    final adapter = FakeAdapter()
      ..on(
        'GET',
        '/hydrology/water-temperature',
        (_) => json(200, {
          'data': available
              ? temperatureJson()
              : {
                  ...temperatureJson(value: null),
                  'reason': 'provider_unavailable',
                },
        }),
      );
    final api = ApiClient(
      Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
    final repository = SurfaceTemperatureRepository(db, api, clock: () => now);
    await db
        .into(db.weatherSnapshots)
        .insert(
          WeatherSnapshotsCompanion.insert(
            kind: 'nearby_waterbodies',
            latitude: 61,
            longitude: 25,
            payload: jsonEncode({
              'items': [
                {
                  'id': 'pond',
                  'kind': 'pond',
                  'centroid': {'latitude': 61, 'longitude': 25},
                },
              ],
            }),
            fetchedAt: now,
          ),
        );
    await repository.refresh('pond');
    now = now.add(const Duration(hours: 2));
    available = false;
    await repository.refresh('pond');
    final saved = await (db.select(
      db.syncState,
    )..where((row) => row.key.equals('surface-temperature/pond'))).getSingle();
    final payload = jsonDecode(saved.value) as Map<String, Object?>;
    expect((payload['data']! as Map<String, Object?>)['temperature_k'], 290.15);
  });

  test(
    'temperature refresh starts when waterbody details arrive later',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime.utc(2025, 7, 1, 12);
      final adapter = FakeAdapter()
        ..on(
          'GET',
          '/hydrology/water-temperature',
          (_) => json(200, {'data': temperatureJson()}),
        );
      final api = ApiClient(
        Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
          ..httpClientAdapter = adapter,
      );
      final repository = SurfaceTemperatureRepository(
        db,
        api,
        clock: () => now,
      );
      final received = Completer<SurfaceTemperature>();
      final subscription = repository.watch('late').listen((value) {
        if (value != null && !received.isCompleted) received.complete(value);
      });
      addTearDown(subscription.cancel);
      expect(await repository.watch('late').first, isNull);
      await db
          .into(db.weatherSnapshots)
          .insert(
            WeatherSnapshotsCompanion.insert(
              kind: 'nearby_waterbodies',
              latitude: 61,
              longitude: 25,
              payload: jsonEncode({
                'items': [
                  {
                    'id': 'late',
                    'kind': 'pond',
                    'centroid': {'latitude': 61, 'longitude': 25},
                  },
                ],
              }),
              fetchedAt: now,
            ),
          );
      expect(
        (await received.future.timeout(const Duration(seconds: 2)))
            .temperatureK,
        290.15,
      );
      expect(adapter.requests, hasLength(1));
    },
  );

  for (final river in [false, true]) {
    testWidgets('card keeps the temperature concise, river=$river', (
      tester,
    ) async {
      final now = DateTime.utc(2025, 7, 1, 12);
      final bundle = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesOwnerProvider.overrideWithValue(null),
            activityClockProvider.overrideWith((ref) => Stream.value(now)),
            hybridBundleProvider.overrideWith((ref) async => bundle),
            surfaceTemperatureProvider.overrideWith((ref, id) {
              if (river) {
                throw StateError('River section must not use centroid');
              }
              return Stream.value(
                SurfaceTemperature.fromJson(temperatureJson(), now),
              );
            }),
            sectionSurfaceTemperatureProvider.overrideWith((ref, point) {
              expect(point, (
                id: '11111111-1111-4111-8111-111111111111',
                latitude: 61.0,
                longitude: 25.0,
              ));
              return Stream.value(
                SurfaceTemperature.fromJson({
                  ...temperatureJson(),
                  'model_kind': 'river_weather_response',
                }, now),
              );
            }),
            waterbodyFishProvider.overrideWith(
              (ref, id) => Stream.value(
                WaterbodyFishFacts(
                  species: const [],
                  status: 'unknown',
                  at: now,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => Scaffold(
                body: SingleChildScrollView(
                  child: WaterbodyCard(
                    summary: const WaterbodySummary(
                      id: '11111111-1111-4111-8111-111111111111',
                      name: 'Pond',
                      distanceM: 0,
                    ),
                    depths: const WaterbodyDepths(
                      mode: DepthMode.none,
                      meanDepthM: null,
                      meanDepthModelled: false,
                      deepestMinM: null,
                      deepestMaxM: null,
                      attributions: [],
                      zones: {
                        'type': 'FeatureCollection',
                        'features': <Object?>[],
                      },
                    ),
                    format: MeasurementFormatter(
                      units: const DisplayUnits(),
                      l10n: AppLocalizations.of(context),
                    ),
                    section: river ? (latitude: 61.0, longitude: 25.0) : null,
                    onClose: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Surface water temperature'), findsOneWidget);
      expect(find.text('≈ 17\u00a0°C'), findsOneWidget);
      expect(find.textContaining('(estimate)'), findsNothing);
      expect(
        find.textContaining('accuracy for this waterbody is unverified'),
        findsNothing,
      );
      expect(
        find.textContaining(
          river ? 'NASA POWER · USGS · SYKE' : 'NASA POWER · SYKE',
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'home activity uses the saved model temperature in the actual model',
    () async {
      final now = DateTime.utc(2025, 7, 1, 12);
      final bundle = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
      );
      final estimate = SurfaceTemperature.fromJson(temperatureJson(), now);
      final container = ProviderContainer(
        overrides: [
          activityWeatherProvider.overrideWith((ref, id) => Stream.value(null)),
          hybridBundleProvider.overrideWith((ref) async => bundle),
          activityClockProvider.overrideWith((ref) => Stream.value(now)),
          surfaceTemperatureProvider.overrideWith(
            (ref, id) => Stream.value(estimate),
          ),
          waterbodyFishProvider.overrideWith(
            (ref, id) => Stream.value(
              WaterbodyFishFacts(
                species: const [LocalFish('Perca fluviatilis')],
                status: 'observed',
                at: now,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      const location = (
        id: 'pond',
        latitude: 61.0,
        longitude: null,
        meanDepthM: 2.0,
      );
      container
        ..listen(surfaceTemperatureProvider('pond'), (_, _) {})
        ..listen(waterbodyFishProvider('pond'), (_, _) {})
        ..listen(waterbodyActivityProvider(location), (_, _) {});
      await Future.wait([
        container.read(hybridBundleProvider.future),
        container.read(activityClockProvider.future),
        container.read(surfaceTemperatureProvider('pond').future),
        container.read(waterbodyFishProvider('pond').future),
      ]);
      final result = await container.read(
        waterbodyActivityProvider(location).future,
      );
      final expected = bundle
          .modelFor('Perca fluviatilis')!
          .assess(
            now,
            currentActivityFacts(
              now,
              latitude: 61,
              meanDepthM: 2,
              waterTemperatureK: 290.15,
            ),
          );
      expect(expected.known, contains('water_temperature'));
      expect(result!.index, closeTo(expected.index!, 1e-9));
    },
  );

  test(
    'stale, future and invalid water estimates never become index facts',
    () {
      final now = DateTime.utc(2025, 7, 1, 12);
      final estimate = SurfaceTemperature.fromJson(temperatureJson(), now);
      expect(estimate.valueAt(now), 290.15);
      expect(estimate.valueAt(now.add(const Duration(days: 1))), isNull);
      expect(estimate.valueAt(now.subtract(const Duration(days: 1))), isNull);
      expect(estimate.provenance['source'], 'water_temperature_model');
      expect(estimate.provenance['method'], 'modelled');
      for (final value in [double.nan, double.infinity, 260.0, 350.0]) {
        expect(
          () => SurfaceTemperature.fromJson(temperatureJson(value: value), now),
          throwsFormatException,
        );
      }
      expect(
        () => SurfaceTemperature.fromJson({
          ...temperatureJson(),
          'method': 'observed',
        }, now),
        throwsFormatException,
      );
      expect(
        SurfaceTemperature.fromJson(
          temperatureJson(value: null),
          now,
        ).valueAt(now),
        isNull,
      );
      expect(
        currentActivityFacts(
          now,
          waterTemperatureK: estimate.valueAt(now),
        )['water_temperature'],
        290.15,
      );
      expect(
        currentActivityFacts(
          now.add(const Duration(days: 1)),
          waterTemperatureK: estimate.valueAt(now.add(const Duration(days: 1))),
        ),
        isNot(contains('water_temperature')),
      );
    },
  );

  test('offline cache is isolated by waterbody and reporting day', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var now = DateTime.utc(2025, 7, 1, 12);
    await db
        .into(db.weatherSnapshots)
        .insert(
          WeatherSnapshotsCompanion.insert(
            kind: 'nearby_waterbodies',
            latitude: 61,
            longitude: 25,
            payload: jsonEncode({
              'items': [
                {
                  'id': 'lake',
                  'kind': 'lake',
                  'centroid': {'latitude': 61, 'longitude': 25},
                },
                {
                  'id': 'sea',
                  'kind': 'sea',
                  'centroid': {'latitude': 61, 'longitude': 25},
                },
              ],
            }),
            fetchedAt: now,
          ),
        );
    final adapter = FakeAdapter()
      ..on(
        'GET',
        '/hydrology/water-temperature',
        (_) => json(200, {'data': temperatureJson()}),
      );
    final api = ApiClient(
      Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
    final repository = SurfaceTemperatureRepository(db, api, clock: () => now);
    await Future.wait([repository.refresh('lake'), repository.refresh('lake')]);
    await repository.refresh('sea');
    expect(adapter.requests, hasLength(1));
    final reopened = SurfaceTemperatureRepository(db, api, clock: () => now);
    expect((await reopened.watch('lake').first)!.valueAt(now), 290.15);
    expect(await reopened.watch('sea').first, isNull);
    await reopened.refresh('lake');
    expect(adapter.requests, hasLength(1));
    now = now.add(const Duration(days: 1));
    expect((await reopened.watch('lake').first)!.valueAt(now), isNull);
  });

  test(
    'saved forecast records model provenance instead of a user measurement',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime.utc(2025, 7, 1, 12);
      final estimate = SurfaceTemperature.fromJson(temperatureJson(), now);
      final repository = ActivityChecksRepository(db);
      await repository.save(
        owner: 'guest',
        waterbody: 'pond',
        species: 'Perca fluviatilis',
        version: '11111111-1111-4111-8111-111111111111',
        at: now,
        inputs: {'water_temperature': 290.15},
        prediction: const HybridAssessment(
          index: null,
          scores: {},
          branchIndices: {},
          known: [],
          missing: [],
          outside: [],
        ),
        waterTemperatureProvenance: estimate.provenance,
      );
      final row = await db.select(db.activityChecks).getSingle();
      final input = jsonDecode(row.inputs) as Map<String, Object?>;
      final provenance = input['provenance']! as Map<String, Object?>;
      expect(
        (provenance['water_temperature']! as Map<String, Object?>)['source'],
        'water_temperature_model',
      );
    },
  );
  test(
    'upgrades a fresh legacy cold-limit cache to explicit freezing metadata',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime.utc(2025, 7, 1, 12);
      final legacy = {
        ...temperatureJson(value: null),
        'reason': 'outside_open_water_domain',
      };
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'surface-temperature/river',
              value: jsonEncode({
                'data': legacy,
                'fetched_at': now.toIso8601String(),
              }),
            ),
          );
      await db
          .into(db.weatherSnapshots)
          .insert(
            WeatherSnapshotsCompanion.insert(
              kind: 'nearby_waterbodies',
              latitude: 48,
              longitude: 33,
              payload: jsonEncode({
                'items': [
                  {
                    'id': 'river',
                    'kind': 'river',
                    'centroid': {'latitude': 48, 'longitude': 33},
                  },
                ],
              }),
              fetchedAt: now,
            ),
          );
      final adapter = FakeAdapter()
        ..on(
          'GET',
          '/hydrology/water-temperature',
          (_) => json(200, {
            'data': {...legacy, 'freezing_possible': true},
          }),
        );
      final repository = SurfaceTemperatureRepository(
        db,
        ApiClient(
          Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
            ..httpClientAdapter = adapter,
        ),
        clock: () => now,
      );
      await repository.refresh('river');
      expect(adapter.requests, hasLength(1));
      final row = await (db.select(
        db.syncState,
      )..where((r) => r.key.equals('surface-temperature/river'))).getSingle();
      final payload = jsonDecode(row.value) as Map<String, Object?>;
      final saved = SurfaceTemperature.fromJson(
        payload['data']! as Map<String, Object?>,
        now,
      );
      expect(saved.freezingPossibleAt(now), true);
      await repository.refresh('river');
      expect(adapter.requests, hasLength(1));
    },
  );
}
