import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_palette.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/waterbody_card.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/fake_adapter.dart';
import '../weather/weather_fixtures.dart';

Map<String, Object?> depthsJson({
  String mode = 'A',
  String? status = 'modelled',
  bool zones = true,
}) => {
  'waterbody_id': 'w1',
  'mode': mode,
  'not_for_navigation': true,
  'mean_depth': status == null
      ? null
      : {'value_m': 17, 'status': status, 'source': 'hydrolakes-v10'},
  'deepest_zone': zones ? {'min_m': 35, 'max_m': 40} : null,
  'datasets': zones
      ? [
          {'id': 'syke-depth-areas', 'attribution': 'Lähde: SYKE'},
        ]
      : <Object?>[],
  'zones': {
    'type': 'FeatureCollection',
    'features': zones
        ? [
            {
              'type': 'Feature',
              'geometry': {'type': 'MultiPolygon', 'coordinates': <Object?>[]},
              'properties': {'depth_min_m': 35, 'depth_max_m': 40},
            },
          ]
        : <Object?>[],
  },
};

/// Square lake outline of 0.01° with its south-west corner at (lon, lat).
Map<String, Object?> outline(double lon, double lat) => {
  'type': 'MultiPolygon',
  'coordinates': [
    [
      [
        [lon, lat],
        [lon + 0.01, lat],
        [lon + 0.01, lat + 0.01],
        [lon, lat + 0.01],
        [lon, lat],
      ],
    ],
  ],
};

void main() {
  group('repository', () {
    late AppDatabase db;
    late FakeAdapter adapter;
    late MapRepository repo;
    var now = DateTime.utc(2026, 11, 30, 12);

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      adapter = FakeAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter;
      now = DateTime.utc(2026, 11, 30, 12);
      repo = MapRepository(db, ApiClient(dio), clock: () => now);
    });

    void serveLake(String id, {String? name = 'Kyyvesi'}) => adapter
      ..on(
        'GET',
        '/waterbodies/nearby',
        (_) => json(200, {
          'data': [
            {
              'id': id,
              'name': name,
              'distance_m': 0,
              'names': <String, Object?>{},
              'name_sources': <String, Object?>{},
            },
          ],
        }),
      )
      ..on(
        'GET',
        '/waterbodies/$id',
        (_) => json(200, {
          'data': {
            'id': id,
            'name': name,
            'names': <String, Object?>{},
            'name_sources': <String, Object?>{},
            'auto_completion_boundary': null,
            'kind': 'reservoir',
            'area_m2': 1234567.0,
            'centroid': {'latitude': 62.0051, 'longitude': 27.0049},
            'geometry': outline(27, 62),
          },
        }),
      )
      ..on(
        'GET',
        '/waterbodies/$id/depths',
        (_) => json(200, {'data': depthsJson()}),
      );

    tearDown(() => db.close());

    test(
      'starts with the built-in base map and keeps the server choice',
      () async {
        expect((await repo.savedBasemap()).id, 'openfreemap-liberty');

        adapter.on(
          'GET',
          '/map/basemaps',
          (_) => json(200, {
            'data': [
              {
                'id': 'own',
                'style_url': 'https://tiles.example/style.json',
                'attribution': '© OpenStreetMap contributors',
                'offline': {'max_tiles': null},
              },
            ],
          }),
        );
        expect((await repo.refreshBasemap()).id, 'own');

        adapter.routes.clear();
        expect(
          (await repo.savedBasemap()).styleUrl,
          'https://tiles.example/style.json',
        );
      },
    );

    test(
      'looks up the waterbody at a tapped point with ~10 m precision',
      () async {
        adapter
          ..on(
            'GET',
            '/waterbodies/nearby',
            (_) => json(200, {
              'data': [
                {'id': 'w1', 'name': null, 'distance_m': 12.5},
              ],
            }),
          )
          ..on(
            'GET',
            '/waterbodies/w1/depths',
            (_) => json(200, {'data': depthsJson()}),
          );

        final found = await repo.waterbodyAt(61.123456, 24.987654);
        expect(found!.id, 'w1');
        expect(found.name, isNull);
        expect(adapter.requests.single.queryParameters, {
          'lat': 61.1235,
          'lon': 24.9877,
          'radius_m': 300,
          'limit': 1,
        });
        final depths = await repo.depths('w1');
        expect(depths.mode, DepthMode.measured);
        expect(depths.hasZones, isTrue);
      },
    );

    test('an opened waterbody is found again without a network', () async {
      serveLake('w1');
      final fetched = await repo.fetchAt(62.005, 27.005);
      expect(fetched!.summary.name, 'Kyyvesi');
      expect(await db.select(db.waterbodyCards).get(), hasLength(1));

      adapter
        ..routes.clear()
        ..requests.clear();
      now = now.add(const Duration(days: 3));
      final saved = await repo.savedAt(62.009, 27.001);
      expect(adapter.requests, isEmpty, reason: 'local database only');
      expect(saved!.summary.id, 'w1');
      expect(saved.summary.name, 'Kyyvesi');
      expect(saved.depths.mode, DepthMode.measured);
      expect(saved.depths.deepestMaxM, 40);
      expect(saved.fetchedAt, DateTime.utc(2026, 11, 30, 12));
      expect(saved.isStale(now), isFalse);
      // A copy without card details (saved by an older version) is stale.
      expect(
        WaterbodyFacts(
          summary: saved.summary,
          depths: saved.depths,
          fetchedAt: now,
        ).isStale(now),
        isTrue,
      );
      expect(saved.isStale(now.add(const Duration(days: 4))), isTrue);

      // Next to the lake, inside its bounding box corner but not on water.
      expect(await repo.savedAt(62.02, 27.005), isNull);
    });

    test('keeps the card details and reuses the weather for 30 min', () async {
      serveLake('w1');
      adapter.on(
        'GET',
        '/weather/forecast',
        (_) => json(200, {'data': forecastData()}),
      );
      var facts = (await repo.fetchAt(62.005, 27.005))!;
      expect(facts.details!.kind, WaterbodyKind.reservoir);
      expect(facts.details!.areaM2, 1234567);

      facts = await repo.refreshWeather(facts);
      final weatherRequest = adapter.requests.last;
      expect(weatherRequest.path, '/weather/forecast');
      expect(weatherRequest.queryParameters, {'lat': 62.01, 'lon': 27.0});
      expect(facts.weather!.current, isNotNull);

      now = now.add(const Duration(minutes: 20));
      final count = adapter.requests.length;
      await repo.refreshWeather(facts);
      expect(adapter.requests.length, count, reason: 'still fresh');

      // Offline later: the saved copy has details and weather.
      adapter.routes.clear();
      final saved = (await repo.savedAt(62.005, 27.005))!;
      expect(saved.details!.kind, WaterbodyKind.reservoir);
      expect(saved.weather!.current, isNotNull);
      expect(saved.weatherFetchedAt, DateTime.utc(2026, 11, 30, 12));
      expect(saved.outline!.distanceMeters(62.03, 27.005), closeTo(2224, 20));
    });

    test(
      'river clicks keep different locations and weather caches offline',
      () async {
        serveLake('river');
        adapter
          ..on(
            'GET',
            '/waterbodies/river',
            (_) => json(200, {
              'data': {
                'id': 'river',
                'name': 'Long river',
                'kind': 'river',
                'area_m2': null,
                'centroid': {'latitude': 62.0, 'longitude': 27.5},
                'geometry': {
                  'type': 'MultiLineString',
                  'coordinates': [
                    [
                      [27.0, 62.0],
                      [28.0, 62.0],
                    ],
                  ],
                },
              },
            }),
          )
          ..on('GET', '/weather/forecast', (request) {
            final payload = forecastData();
            payload['current'] = {
              ...(payload['current']! as Map<String, Object?>),
              'air_temperature_k': request.queryParameters['lon'] == 27.1
                  ? 274.65
                  : 280.65,
            };
            return json(200, {'data': payload});
          });
        final source = (await repo.fetchAt(62, 27.1))!;
        var west = await repo.atSection(source, 62, 27.1);
        west = await repo.refreshWeather(west);
        expect(adapter.requests.last.queryParameters, {
          'lat': 62.0,
          'lon': 27.1,
        });
        var east = await repo.atSection(source, 62, 27.8);
        expect(east.weather, isNull);
        east = await repo.refreshWeather(east);
        expect(adapter.requests.last.queryParameters, {
          'lat': 62.0,
          'lon': 27.8,
        });
        expect(east.travelKey, isNot(west.travelKey));

        adapter.routes.clear();
        final saved = (await repo.savedAt(62.0005, 27.4))!;
        expect(saved.details!.kind, WaterbodyKind.river);
        west = await repo.atSection(saved, 62, 27.1);
        east = await repo.atSection(saved, 62, 27.8);
        expect(west.section, (latitude: 62.0, longitude: 27.1));
        expect(east.section, (latitude: 62.0, longitude: 27.8));
        expect(west.weather!.current!.airTemperatureK, 274.65);
        expect(east.weather!.current!.airTemperatureK, 280.65);
        final another = await repo.atSection(saved, 62, 27.4);
        expect(another.weather, isNull);
      },
    );

    test('asks for travel by car from the approximate position', () async {
      adapter.on(
        'GET',
        '/waterbodies/w1/route',
        (_) => json(200, {
          'data': {
            'waterbody_id': 'w1',
            'mode': 'driving',
            'route': {'distance_m': 18300, 'duration_s': 1460},
            'provider': 'google-routes-v2',
            'attribution': 'Google',
          },
        }),
      );
      final travel = await repo.travel('w1', const GridPoint(61.3, 24.05));
      expect(adapter.requests.single.queryParameters, {
        'lat': 61.3,
        'lon': 24.05,
        'mode': 'driving',
      });
      expect(travel.found, isTrue);
      expect(travel.durationS, 1460);
      expect(TravelEstimate.fromJson({'route': null}).found, isFalse);
    });

    test('keeps only the most recently viewed waterbodies', () async {
      await db.batch(
        (b) => b.insertAll(db.waterbodyCards, [
          for (var i = 0; i < MapRepository.savedLimit; i++)
            WaterbodyCardsCompanion.insert(
              id: 'old$i',
              outline: '{}',
              minLatitude: 0,
              minLongitude: 0,
              maxLatitude: 0,
              maxLongitude: 0,
              depths: '{}',
              fetchedAt: DateTime.utc(2026),
              viewedAt: DateTime.utc(2026, 1, 1, 0, i),
            ),
        ]),
      );
      serveLake('w1');
      await repo.fetchAt(62.005, 27.005);

      final ids = (await db.select(db.waterbodyCards).get()).map((r) => r.id);
      expect(ids, hasLength(MapRepository.savedLimit));
      expect(ids, contains('w1'));
      expect(ids, isNot(contains('old0')));
      expect(ids, contains('old1'));
    });

    test('nothing is saved where the server knows no waterbody', () async {
      adapter.on(
        'GET',
        '/waterbodies/nearby',
        (_) => json(200, {'data': <Object?>[]}),
      );
      expect(await repo.fetchAt(62.005, 27.005), isNull);
      expect(await db.select(db.waterbodyCards).get(), isEmpty);
    });
  });

  group('card', () {
    Future<void> show(
      WidgetTester tester,
      WaterbodyDepths depths, {
      DateTime? savedAt,
      WaterbodyDetails? details,
      double? distanceM,
      TravelEstimate? travel,
      double? waterTemperatureK,
      ForecastFacts? weather,
      bool? favorite,
      VoidCallback? onToggleFavorite,
      bool depthGridPending = false,
    }) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hybridBundleProvider.overrideWith(
              (ref) => Completer<HybridBundle>().future,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: WaterbodyCard(
                summary: const WaterbodySummary(
                  id: '11111111-1111-4111-8111-111111111111',
                  name: null,
                  distanceM: 0,
                ),
                depths: depths,
                expanded: true,
                format: MeasurementFormatter(
                  units: const DisplayUnits(),
                  l10n: l10n,
                ),
                savedAt: savedAt,
                details: details,
                distanceM: distanceM,
                travel: travel,
                waterTemperatureK: waterTemperatureK,
                weather: weather,
                favorite: favorite,
                onToggleFavorite: onToggleFavorite,
                depthGridPending: depthGridPending,
                onClose: () {},
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('a depth grid being computed is a single quiet line', (
      tester,
    ) async {
      await show(tester, WaterbodyDepths.fromJson(depthsJson()));
      expect(find.byKey(const ValueKey('depth-grid-pending')), findsNothing);

      await show(
        tester,
        WaterbodyDepths.fromJson(depthsJson()),
        depthGridPending: true,
      );
      expect(find.text('Depths are being prepared…'), findsOneWidget);
    });

    testWidgets(
      'water temperature is compact and never replaced with air temperature',
      (tester) async {
        await show(
          tester,
          WaterbodyDepths.fromJson(depthsJson()),
          weather: ForecastFacts.fromJson(forecastData()),
        );
        expect(find.text('—'), findsOneWidget);
        expect(find.byTooltip('Surface water temperature'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        await show(
          tester,
          WaterbodyDepths.fromJson(depthsJson()),
          waterTemperatureK: 282.65,
        );
        expect(find.text('9.5 °C'), findsOneWidget);
        expect(find.byIcon(Icons.water_drop_outlined), findsOneWidget);
      },
    );
    testWidgets(
      'expanded river details retain their type and source-only depths',
      (tester) async {
        final details = WaterbodyDetails.fromJson({
          'kind': 'river',
          'source': {'id': 'osm-rivers'},
          'area_m2': 125000,
          'centroid': {'latitude': 64.22, 'longitude': 27.72},
        });
        expect(details.kind, WaterbodyKind.river);
        await show(
          tester,
          WaterbodyDepths.fromJson({
            'waterbody_id': 'w1',
            'mode': 'C',
            'mean_depth': null,
            'datasets': <Object?>[],
            'zones': {'type': 'FeatureCollection', 'features': <Object?>[]},
          }),
          details: details,
        );
        expect(find.byTooltip('River'), findsOneWidget);
        expect(
          find.text('© OpenStreetMap contributors · ODbL 1.0'),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('missing-measured-depths')),
          findsOneWidget,
        );
        expect(find.byTooltip('Average depth'), findsNothing);
      },
    );

    testWidgets(
      'expanded missing depths is a full-width warning at the bottom',
      (tester) async {
        await show(tester, WaterbodyDepths.fromJson(depthsJson(mode: 'C')));
        final warning = find.byKey(const ValueKey('missing-measured-depths'));
        final container = tester.widget<Container>(warning);
        expect(
          (container.decoration! as BoxDecoration).color,
          AppPalette.warning,
        );
        expect(tester.getSize(warning).width, greaterThan(700));
        expect(
          tester.getTopLeft(warning).dy,
          greaterThan(tester.getTopLeft(find.text('Not for navigation')).dy),
        );
        expect(
          tester.getTopLeft(find.byTooltip('Average depth')).dy,
          lessThan(tester.getTopLeft(find.byType(HybridForecastPanel)).dy),
        );
      },
    );
    testWidgets('mode A shows the deepest class as a range and sources', (
      tester,
    ) async {
      await show(tester, WaterbodyDepths.fromJson(depthsJson()));

      expect(find.text('Unnamed waterbody'), findsOneWidget);
      expect(find.text('Measured depths'), findsOneWidget);
      expect(find.text('35 m – 40 m'), findsOneWidget);
      expect(find.text('≈ 17 m (estimate)'), findsOneWidget);
      expect(find.text('Sources: Lähde: SYKE'), findsOneWidget);
      expect(find.text('Not for navigation'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off), findsNothing);
    });

    testWidgets('a saved copy shown offline says when it was saved', (
      tester,
    ) async {
      await show(
        tester,
        WaterbodyDepths.fromJson(depthsJson()),
        savedAt: DateTime(2026, 11, 27, 12),
      );
      expect(find.text('No connection. Saved on Nov 27, 2026'), findsOneWidget);
      expect(find.text('35 m – 40 m'), findsOneWidget);
    });

    testWidgets('shows the kind, area and distance from the user', (
      tester,
    ) async {
      await show(
        tester,
        WaterbodyDepths.fromJson(depthsJson()),
        details: const WaterbodyDetails(
          kind: WaterbodyKind.reservoir,
          areaM2: 12340000,
          centroidLatitude: 62,
          centroidLongitude: 27,
        ),
        distanceM: 23456,
      );
      expect(find.text('12.3\u00a0km²'), findsOneWidget);
      expect(find.text('≈ 23\u00a0km'), findsOneWidget);
    });

    testWidgets('the star adds and removes a favourite', (tester) async {
      var toggles = 0;
      await show(
        tester,
        WaterbodyDepths.fromJson(depthsJson()),
        favorite: false,
        onToggleFavorite: () => toggles++,
      );
      await tester.tap(find.byTooltip('Add to favourites'));
      expect(toggles, 1);

      await show(
        tester,
        WaterbodyDepths.fromJson(depthsJson()),
        favorite: true,
      );
      expect(find.byTooltip('Remove from favourites'), findsOneWidget);

      await show(tester, WaterbodyDepths.fromJson(depthsJson()));
      expect(find.byIcon(Icons.star_border), findsNothing);
    });

    testWidgets('travel time is rounded to 5 minutes', (tester) async {
      await show(
        tester,
        WaterbodyDepths.fromJson(depthsJson()),
        travel: const TravelEstimate(distanceM: 18300, durationS: 1460),
      );
      expect(find.text('25 min · 18\u00a0km'), findsOneWidget);

      await show(
        tester,
        WaterbodyDepths.fromJson(depthsJson()),
        travel: const TravelEstimate(distanceM: 95000, durationS: 4700),
      );
      expect(find.text('1 h 20 min · 95\u00a0km'), findsOneWidget);

      await show(
        tester,
        WaterbodyDepths.fromJson(depthsJson()),
        travel: const TravelEstimate(distanceM: null, durationS: null),
      );
      expect(find.text('No road route found'), findsOneWidget);
    });

    testWidgets('within the position precision it says near you', (
      tester,
    ) async {
      await show(tester, WaterbodyDepths.fromJson(depthsJson()), distanceM: 0);
      expect(find.text('Near you'), findsOneWidget);
    });

    testWidgets('modes B and C never show a depth map range', (tester) async {
      await show(
        tester,
        WaterbodyDepths.fromJson(
          depthsJson(mode: 'B', status: 'reported', zones: false),
        ),
      );
      expect(find.text('Overall depth only, no depth map'), findsOneWidget);
      expect(find.text('17 m'), findsOneWidget);
      expect(find.text('Deepest zone'), findsNothing);

      await show(
        tester,
        WaterbodyDepths.fromJson(
          depthsJson(mode: 'C', status: null, zones: false),
        ),
      );
      expect(find.text('No measured depths'), findsOneWidget);
      expect(find.text('Average depth'), findsNothing);
      expect(find.text('Not for navigation'), findsOneWidget);
    });
  });
}
