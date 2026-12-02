import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/features/trips/presentation/trip_route_map.dart';
import 'package:fishtactix/features/trips/presentation/trip_route_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, Object?> routeRoad() => {
  'status': 'available',
  'duration_seconds': 900,
  'distance_m': 5000,
  'provider': tripMapRoutingProvider,
  'attribution': 'Full routing credits',
  'fetched_at': '2026-12-02T10:00:00Z',
  'geometry_status': 'available',
  'geometry_reason': null,
  'geometry': {
    'type': 'MultiLineString',
    'coordinates': [
      [
        [30, 50],
        [30.2, 50.2],
      ],
      [
        [30.3, 50.3],
        [30.4, 50.4],
      ],
    ],
  },
  'usage': {
    'credits': 2,
    'budget_policy': 'soft_actual_cost',
    'charge_status': 'settled',
  },
};
Map<String, Object?> routePreview(Map<String, Object?> road) => {
  'schema_version': 'trip-preview/v1',
  'road': road,
  'arrival': {
    'status': 'unavailable',
    'basis': null,
    'earliest_at': null,
    'latest_exclusive_at': null,
    'destination_local_start_date': null,
    'destination_local_end_exclusive_date': null,
    'reason': 'missing_timezone',
  },
  'stay_forecast': {'status': 'unavailable', 'window': null},
  'after_arrival_forecast': {
    'status': 'unavailable',
    'window': null,
    'uncertain_until_at': null,
  },
};
void main() {
  test('canonical geometry retains separate source segments and usage', () {
    final road = TripRoadEstimate.fromJson(routeRoad());
    expect(road.supportsPlanningMap, isTrue);
    expect(road.geometry!.lines.length, 2);
    expect(road.geometry!.lines.first.last, TripGeoPoint(50.2, 30.2));
    final restored = TripRoadEstimate.fromJson(road.toJson());
    expect(restored.geometry!.toJson(), road.geometry!.toJson());
    expect(restored.usage!.credits, 2);
  });
  test('known bad geometry is rejected, never converted into no route', () {
    for (final coordinates in [
      <Object?>[],
      [<Object?>[]],
      [
        [
          [30, 50],
        ],
      ],
      [
        [
          [30, 50],
          [181, 50],
        ],
      ],
      [
        [
          [30, 50],
          [30, double.nan],
        ],
      ],
      [
        [
          [30, 50],
          [30, 50, 8],
        ],
      ],
    ]) {
      expect(
        () => TripRoadEstimate.fromJson({
          ...routeRoad(),
          'geometry': {'type': 'MultiLineString', 'coordinates': coordinates},
        }),
        throwsFormatException,
      );
    }
    expect(
      () => TripRoadEstimate.fromJson({
        ...routeRoad(),
        'status': 'no_route',
        'duration_seconds': null,
        'distance_m': null,
      }),
      throwsFormatException,
    );
    expect(
      () => TripRoadEstimate.fromJson({
        ...routeRoad(),
        'geometry_status': 'unavailable',
      }),
      throwsFormatException,
    );
  });
  late AppDatabase db;
  late ProviderContainer container;
  late TripDraft draft;
  late Dio dio;
  var calls = 0;
  var fail = false;
  Map<String, Object?>? nextRoad;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    calls = 0;
    fail = false;
    nextRoad = null;
    dio = Dio();
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          calls++;
          if (fail) {
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.badResponse,
                response: Response<Object?>(
                  requestOptions: request,
                  statusCode: 503,
                ),
              ),
            );
            return;
          }
          handler.resolve(
            Response<Map<String, Object?>>(
              requestOptions: request,
              statusCode: 200,
              data: {'data': routePreview(nextRoad ?? routeRoad())},
            ),
          );
        },
      ),
    );
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tripOwnerProvider.overrideWithValue('guest'),
        displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
        apiClientProvider.overrideWithValue(ApiClient(dio)),
      ],
    );
    draft = TripDraft(
      id: '34f84144-329b-4ef7-9ac4-85cc498ba331',
      ownerId: 'guest',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      origin: TripPlace(point: TripGeoPoint(50, 30)),
      destination: TripPlace(point: TripGeoPoint(51, 31)),
      plannedTravelSeconds: 86400,
    );
    await container.read(tripsRepositoryProvider).save(draft);
  });
  tearDown(() async {
    container.dispose();
    dio.close(force: true);
    await db.close();
  });
  Future<void> save(Map<String, Object?> road) async {
    final store = container.read(localTripStoreProvider);
    expect(
      await store.saveFacts(
        ownerId: 'guest',
        tripId: draft.id,
        contextKey: draft.factContextKey,
        requestGeneration: store.generation,
        expectedDraftPayload: jsonEncode(draft.toJson()),
        payload: routePreview(road),
        fetchedAt: DateTime.utc(2026, 12, 2),
      ),
      isTrue,
    );
  }

  Widget app(Widget home) => UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
  testWidgets(
    'cached route opens offline without calls and never connects source gaps',
    (tester) async {
      await save(routeRoad());
      TripRouteMapData? map;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TripRouteScreen(
                      draftId: draft.id,
                      mapBuilder: (_, data) {
                        map = data;
                        return const Text('map fixture');
                      },
                    ),
                  ),
                ),
                child: const Text('open route'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open route'));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(map!.origin, draft.origin!.point);
      expect(map!.destination, draft.destination!.point);
      expect(map!.geometry!.lines.length, 2);
      expect(map!.geometry!.lines.last.last, isNot(draft.destination!.point));
      await tester.scrollUntilVisible(find.text('Full routing credits'), 180);
      expect(find.text('Full routing credits'), findsOneWidget);
      expect(find.textContaining('Retrieved (UTC):'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(
        await container
            .read(tripsRepositoryProvider)
            .watch('guest', draft.id)
            .first,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
  testWidgets('legacy Google estimate is not projected on the planning map', (
    tester,
  ) async {
    await save({
      ...routeRoad(),
      'provider': 'google-routes-v1',
      'attribution': 'Old Google credit',
    });
    TripRouteMapData? map;
    await tester.pumpWidget(
      app(
        TripRouteScreen(
          draftId: draft.id,
          mapBuilder: (_, data) {
            map = data;
            return const Text('map fixture');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(map!.geometry, isNull);
    expect(find.text('0 d 0 h 15 min 0 s'), findsNothing);
    expect(find.text('Old Google credit'), findsNothing);
    expect(find.textContaining('Previous route estimates'), findsOneWidget);
    expect(calls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets('explicit refresh requests facts; '
      'context edit removes cached geometry', (tester) async {
    TripRouteMapData? map;
    await tester.pumpWidget(
      app(
        TripRouteScreen(
          draftId: draft.id,
          mapBuilder: (_, data) {
            map = data;
            return const Text('map fixture');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(map!.geometry, isNull);
    await tester.ensureVisible(find.text('Update trip facts'));
    await tester.tap(find.text('Update trip facts'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(map!.geometry, isNotNull);
    await container
        .read(tripsRepositoryProvider)
        .update(
          'guest',
          draft.id,
          (value) => value.copyWith(
            destination: TripPlace(point: TripGeoPoint(52, 32)),
          ),
        );
    await tester.pumpAndSettle();
    expect(map!.destination, TripGeoPoint(52, 32));
    expect(map!.geometry, isNull);
    expect(calls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets('failed explicit refresh retains cached route and source date', (
    tester,
  ) async {
    await save(routeRoad());
    fail = true;
    TripRouteMapData? map;
    await tester.pumpWidget(
      app(
        TripRouteScreen(
          draftId: draft.id,
          mapBuilder: (_, data) {
            map = data;
            return const Text('map fixture');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Update trip facts'));
    await tester.tap(find.text('Update trip facts'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(map!.geometry!.lines.length, 2);
    expect(find.textContaining('Saved data is retained'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'a confirmed no route remains different from missing route geometry',
    (tester) async {
      await save({
        ...routeRoad(),
        'status': 'no_route',
        'duration_seconds': null,
        'distance_m': null,
        'geometry': null,
        'geometry_status': 'unavailable',
      });
      await tester.pumpWidget(
        app(
          TripRouteScreen(
            draftId: draft.id,
            mapBuilder: (_, data) => const Text('map fixture'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('The provider found no road route.'),
        180,
      );
      expect(find.text('The provider found no road route.'), findsOneWidget);
      expect(calls, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'zero road time and unknown arrival survive narrow large-text layout',
    (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await save({...routeRoad(), 'duration_seconds': 0, 'distance_m': 0});
      await tester.pumpWidget(
        app(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: TripRouteScreen(
              draftId: draft.id,
              mapBuilder: (_, data) => const Text('offline map fixture'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('0 d 0 h 0 min 0 s'), 180);
      expect(find.text('0 d 0 h 0 min 0 s'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Arrival dates cannot yet be determined.'),
        180,
      );
      expect(
        find.text('Arrival dates cannot yet be determined.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(calls, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
  for (final reason in [
    'source_unavailable',
    'authority_unavailable',
    'known_impassable',
    'no_route',
  ]) {
    testWidgets(
      '200 $reason updates the cached line according to source authority',
      (tester) async {
        await save(routeRoad());
        nextRoad = {
          ...routeRoad(),
          'status': reason == 'no_route' ? 'no_route' : 'unavailable',
          'duration_seconds': null,
          'distance_m': null,
          'geometry': null,
          'geometry_status': 'unavailable',
          'geometry_reason': reason,
        };
        TripRouteMapData? map;
        await tester.pumpWidget(
          app(
            TripRouteScreen(
              draftId: draft.id,
              mapBuilder: (_, data) {
                map = data;
                return const Text('map fixture');
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(map!.geometry, isNotNull);
        await tester.ensureVisible(find.text('Update trip facts'));
        await tester.tap(find.text('Update trip facts'));
        await tester.pumpAndSettle();
        expect(calls, 1);
        if (reason == 'source_unavailable' ||
            reason == 'authority_unavailable') {
          expect(map!.geometry, isNotNull);
          expect(find.textContaining('Saved data is retained'), findsOneWidget);
        } else {
          expect(map!.geometry, isNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
}
