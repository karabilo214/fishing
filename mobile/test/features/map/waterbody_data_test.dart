import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/network/fake_adapter.dart';
import '../weather/weather_fixtures.dart';

Map<String, Object?> routeData({bool found = true}) => {
  'waterbody_id': 'lake',
  'mode': 'driving',
  'route': found ? {'distance_m': 18300, 'duration_s': 1460} : null,
  'provider': 'google-routes-v2',
  'attribution': 'Google',
};

ResponseBody _delayedRoute(Completer<void> reply) =>
    _delayedData(reply, {'data': routeData()});

ResponseBody _delayedData(Completer<void> reply, Object data) => ResponseBody(
  Stream<Uint8List>.fromFuture(
    reply.future.then((_) => Uint8List.fromList(utf8.encode(jsonEncode(data)))),
  ),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

class _LocalSession extends SessionController {
  @override
  SessionState build() => const Guest();
  void replace(SessionState value) {
    if (!identical(state, value)) state = value;
  }
}

void main() {
  test('unknown source kind is not silently presented as a lake', () {
    final details = WaterbodyDetails.fromJson({
      'kind': 'unknown_source_kind',
      'centroid': {'latitude': 61, 'longitude': 24},
    });
    expect(details.kind.name, 'unknown');
  });
  test(
    'waterbody source metadata is retained without manufacturing values',
    () {
      final details = WaterbodyDetails.fromJson({
        'kind': 'river',
        'name_source': 'source-name',
        'country_code': 'FI',
        'source': {'id': 'source-outline', 'record': 'record-1'},
        'centroid': {'latitude': 61, 'longitude': 24},
      });
      expect(details.source, 'source-outline');
      expect(details.sourceRecord, 'record-1');
      expect(details.nameSource, 'source-name');
      expect(details.countryCode, 'FI');
      expect(details.areaM2, isNull);
    },
  );

  group('SQLite card and private travel snapshots', () {
    late AppDatabase db;
    late FakeAdapter adapter;
    late MapRepository repo;
    String? owner;
    var closed = false;
    var now = DateTime.utc(2026, 12, 2, 12);
    const from = GridPoint(61.3, 24.05);
    const west = (latitude: 62.0, longitude: 27.1);
    const east = (latitude: 62.0, longitude: 27.8);
    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      adapter = FakeAdapter();
      owner = guestUserId;
      closed = false;
      now = DateTime.utc(2026, 12, 2, 12);
      await db
          .into(db.syncState)
          .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
      repo = MapRepository(
        db,
        ApiClient(
          Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
            ..httpClientAdapter = adapter,
        ),
        clock: () => now,
        isOwner: (id) => owner == id,
      );
    });
    tearDown(() async {
      repo.dispose();
      if (!closed) await db.close();
    });

    Future<void> seedWeatherCard(String id, String kind) => db
        .into(db.waterbodyCards)
        .insert(
          WaterbodyCardsCompanion.insert(
            id: id,
            name: Value(id),
            outline: jsonEncode({
              'type': 'Polygon',
              'coordinates': [
                [
                  [27.0, 62.0],
                  [27.01, 62.0],
                  [27.01, 62.01],
                  [27.0, 62.01],
                  [27.0, 62.0],
                ],
              ],
            }),
            minLatitude: 62,
            maxLatitude: 62.01,
            minLongitude: 27,
            maxLongitude: 27.01,
            details: Value(
              jsonEncode({
                'kind': kind,
                'centroid': {'latitude': 62.005, 'longitude': 27.005},
              }),
            ),
            depths: jsonEncode({
              'mode': 'C',
              'zones': {'type': 'FeatureCollection', 'features': <Object?>[]},
            }),
            weather: Value(jsonEncode(forecastData())),
            weatherFetchedAt: Value(now.subtract(const Duration(hours: 2))),
            fetchedAt: now,
            viewedAt: now,
          ),
        )
        .then((_) {});

    test(
      'invalid lake weather cannot poison its saved SQLite forecast',
      () async {
        await seedWeatherCard('lake', 'lake');
        final original = (await repo.watchWaterbody('lake').first)!;
        adapter.on(
          'GET',
          '/weather/forecast',
          (_) => json(200, {
            'data': {...forecastData(), 'updated_at': 'private-location-token'},
          }),
        );
        await expectLater(
          repo.refreshWeather(original),
          throwsA(
            isA<UnexpectedFailure>().having(
              (failure) => failure.cause.toString(),
              'safe cause',
              isNot(contains('private-location-token')),
            ),
          ),
        );
        final saved = (await repo.watchWaterbody('lake').first)!;
        expect(
          saved.weather!.current!.airTemperatureK,
          original.weather!.current!.airTemperatureK,
        );
        expect(saved.weatherFetchedAt, original.weatherFetchedAt);
      },
    );
    test(
      'invalid section weather cannot poison its separate SQLite forecast',
      () async {
        await seedWeatherCard('river', 'river');
        await db
            .into(db.weatherSnapshots)
            .insert(
              WeatherSnapshotsCompanion.insert(
                kind: 'river-weather/62.0/27.1',
                latitude: 62,
                longitude: 27.1,
                payload: jsonEncode(forecastData()),
                fetchedAt: now.subtract(const Duration(hours: 2)),
              ),
            );
        final original = (await repo
            .watchWaterbody('river', section: west)
            .first)!;
        adapter.on(
          'GET',
          '/weather/forecast',
          (_) => json(200, {
            'data': {...forecastData(), 'provider': null},
          }),
        );
        await expectLater(
          repo.refreshWeather(original),
          throwsA(isA<AppFailure>()),
        );
        final saved = (await repo
            .watchWaterbody('river', section: west)
            .first)!;
        expect(
          saved.weather!.current!.airTemperatureK,
          original.weather!.current!.airTemperatureK,
        );
        expect(saved.weatherFetchedAt, original.weatherFetchedAt);
      },
    );
    test(
      'route survives reopening offline with source and original timestamp',
      () async {
        adapter.on(
          'GET',
          '/waterbodies/lake/route',
          (_) => json(200, {'data': routeData()}),
        );
        await repo.travel('lake', from, ownerId: guestUserId);
        repo.dispose();
        repo = MapRepository(
          db,
          ApiClient(
            Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
              ..httpClientAdapter = adapter,
          ),
          isOwner: (id) => owner == id,
        );
        adapter.routes.clear();
        final saved = await repo.watchTravel(guestUserId, 'lake', from).first;
        expect(saved!.estimate.durationS, 1460);
        expect(saved.estimate.provider, 'google-routes-v2');
        expect(saved.estimate.attribution, 'Google');
        expect(saved.fetchedAt, now);
        expect(adapter.requests, hasLength(1));
      },
    );
    test(
      'route cache budget evicts oldest per owner and retains replacements',
      () async {
        await db.batch(
          (batch) => batch.insertAll(db.waterbodyTravelSnapshots, [
            for (var i = 0; i < MapRepository.savedLimit; i++)
              WaterbodyTravelSnapshotsCompanion.insert(
                ownerId: guestUserId,
                contextKey: 'seed-$i',
                waterbodyId: 'lake',
                payload: jsonEncode(routeData()),
                fetchedAt: now.subtract(
                  Duration(minutes: MapRepository.savedLimit - i),
                ),
              ),
            WaterbodyTravelSnapshotsCompanion.insert(
              ownerId: 'other-owner',
              contextKey: 'other',
              waterbodyId: 'lake',
              payload: jsonEncode(routeData()),
              fetchedAt: DateTime.utc(2020),
            ),
          ]),
        );
        adapter.on(
          'GET',
          '/waterbodies/lake/route',
          (_) => json(200, {'data': routeData()}),
        );
        await repo.travel('lake', from, ownerId: guestUserId);
        var rows = await db.select(db.waterbodyTravelSnapshots).get();
        expect(
          rows.where((row) => row.ownerId == guestUserId),
          hasLength(MapRepository.savedLimit),
        );
        expect(rows.any((row) => row.contextKey == 'seed-0'), isFalse);
        now = now.add(const Duration(minutes: 1));
        await repo.travel('lake', from, ownerId: guestUserId);
        rows = await db.select(db.waterbodyTravelSnapshots).get();
        expect(
          rows.where((row) => row.ownerId == guestUserId),
          hasLength(MapRepository.savedLimit),
        );
        expect(rows.any((row) => row.contextKey == 'seed-1'), isTrue);
        now = now.add(const Duration(minutes: 1));
        await repo.travel(
          'lake',
          const GridPoint(61.31, 24.05),
          ownerId: guestUserId,
        );
        rows = await db.select(db.waterbodyTravelSnapshots).get();
        expect(
          rows.where((row) => row.ownerId == guestUserId),
          hasLength(MapRepository.savedLimit),
        );
        expect(rows.any((row) => row.contextKey == 'seed-1'), isFalse);
        expect(
          rows.singleWhere((row) => row.ownerId == 'other-owner').fetchedAt,
          DateTime.utc(2020),
        );
        expect(
          (await repo.watchTravel(guestUserId, 'lake', from).first)!.fetchedAt,
          now.subtract(const Duration(minutes: 1)),
        );
      },
    );
    test(
      'origin, destination section, mode and owner isolate route snapshots',
      () async {
        adapter.on(
          'GET',
          '/waterbodies/lake/route',
          (_) => json(200, {'data': routeData()}),
        );
        await repo.travel('lake', from, ownerId: guestUserId, section: west);
        expect(
          await repo
              .watchTravel(guestUserId, 'lake', from, section: west)
              .first,
          isNotNull,
        );
        expect(
          await repo
              .watchTravel(guestUserId, 'lake', from, section: east)
              .first,
          isNull,
        );
        expect(await repo.watchTravel(guestUserId, 'lake', from).first, isNull);
        expect(
          await repo
              .watchTravel(
                guestUserId,
                'lake',
                const GridPoint(61.31, 24.05),
                section: west,
              )
              .first,
          isNull,
        );
        expect(
          await repo
              .watchTravel(
                guestUserId,
                'lake',
                from,
                section: west,
                mode: 'walking',
              )
              .first,
          isNull,
        );
        expect(
          await repo
              .watchTravel('other-owner', 'lake', from, section: west)
              .first,
          isNull,
        );
      },
    );
    test(
      'normalizes origin and target consistently for request and lookup',
      () async {
        adapter.on(
          'GET',
          '/waterbodies/lake/route',
          (_) => json(200, {'data': routeData()}),
        );
        await repo.travel(
          'lake',
          const GridPoint(61.304, 24.054),
          ownerId: guestUserId,
          section: (latitude: 62.000001, longitude: 27.100001),
        );
        expect(adapter.requests.single.queryParameters, {
          'lat': 61.3,
          'lon': 24.05,
          'mode': 'driving',
          'destination_lat': 62.0,
          'destination_lon': 27.1,
        });
        expect(
          await repo
              .watchTravel(guestUserId, 'lake', from, section: west)
              .first,
          isNotNull,
        );
      },
    );
    test('unknown is distinct from a saved no-route '
        'and failed refresh never renews it', () async {
      expect(await repo.watchTravel(guestUserId, 'lake', from).first, isNull);
      adapter.on(
        'GET',
        '/waterbodies/lake/route',
        (_) => json(200, {'data': routeData(found: false)}),
      );
      await repo.travel('lake', from, ownerId: guestUserId);
      final original = await repo.watchTravel(guestUserId, 'lake', from).first;
      expect(original!.estimate.found, isFalse);
      now = now.add(const Duration(days: 30));
      adapter.on(
        'GET',
        '/waterbodies/lake/route',
        (_) => json(503, {'code': 'route_provider_unavailable'}),
      );
      await expectLater(
        repo.travel('lake', from, ownerId: guestUserId),
        throwsA(isA<AppFailure>()),
      );
      final saved = await repo.watchTravel(guestUserId, 'lake', from).first;
      expect(saved!.estimate.found, isFalse);
      expect(saved.fetchedAt, original.fetchedAt);
    });
    test('foreign or malformed route response '
        'cannot overwrite an earlier observation', () async {
      adapter.on(
        'GET',
        '/waterbodies/lake/route',
        (_) => json(200, {'data': routeData()}),
      );
      await repo.travel('lake', from, ownerId: guestUserId);
      for (final invalid in [
        {...routeData(), 'waterbody_id': 'other-waterbody'},
        {
          ...routeData(),
          'route': {'distance_m': -1, 'duration_s': 4},
        },
        {...routeData(), 'route': <String, Object?>{}},
      ]) {
        adapter.on(
          'GET',
          '/waterbodies/lake/route',
          (_) => json(200, {'data': invalid}),
        );
        await expectLater(
          repo.travel('lake', from, ownerId: guestUserId),
          throwsA(isA<AppFailure>()),
        );
      }
      expect(
        (await repo.watchTravel(guestUserId, 'lake', from).first)!
            .estimate
            .durationS,
        1460,
      );
    });
    test('late route after logout cannot recreate private rows', () async {
      final entered = Completer<void>();
      final reply = Completer<void>();
      adapter.on('GET', '/waterbodies/lake/route', (_) {
        entered.complete();
        return _delayedRoute(reply);
      });
      final request = repo.travel('lake', from, ownerId: guestUserId);
      await entered.future;
      owner = null;
      await db.clearAll();
      reply.complete();
      await request;
      expect(await db.select(db.waterbodyTravelSnapshots).get(), isEmpty);
    });
    test(
      'late route after account change cannot be attributed to the new account',
      () async {
        final entered = Completer<void>();
        final reply = Completer<void>();
        adapter.on('GET', '/waterbodies/lake/route', (_) {
          entered.complete();
          return _delayedRoute(reply);
        });
        final request = repo.travel('lake', from, ownerId: guestUserId);
        await entered.future;
        owner = 'account-b';
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'account',
                value: jsonEncode({'id': owner}),
              ),
            );
        reply.complete();
        await request;
        expect(await db.select(db.waterbodyTravelSnapshots).get(), isEmpty);
        expect(await repo.watchTravel(guestUserId, 'lake', from).first, isNull);
      },
    );
    test('late route does not access a disposed closed database', () async {
      final entered = Completer<void>();
      final reply = Completer<void>();
      adapter.on('GET', '/waterbodies/lake/route', (_) {
        entered.complete();
        return _delayedRoute(reply);
      });
      final request = repo.travel('lake', from, ownerId: guestUserId);
      await entered.future;
      repo.dispose();
      await db.close();
      closed = true;
      reply.complete();
      await expectLater(request, completes);
    });
    test(
      'session generation cancels a route even with unchanged owner data',
      () async {
        final entered = Completer<void>();
        final reply = Completer<void>();
        adapter.on('GET', '/waterbodies/lake/route', (_) {
          entered.complete();
          return _delayedRoute(reply);
        });
        final request = repo.travel('lake', from, ownerId: guestUserId);
        await entered.future;
        repo.invalidateSession();
        reply.complete();
        await request;
        expect(await db.select(db.waterbodyTravelSnapshots).get(), isEmpty);
      },
    );
    test(
      'derived owner listener cancels guest logout and re-entry ABA',
      () async {
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            apiClientProvider.overrideWithValue(
              ApiClient(
                Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
                  ..httpClientAdapter = adapter,
              ),
            ),
            sessionControllerProvider.overrideWith(_LocalSession.new),
          ],
        );
        addTearDown(container.dispose);
        final persisted = container.read(mapRepositoryProvider);
        final entered = Completer<void>();
        final reply = Completer<void>();
        adapter.on('GET', '/waterbodies/lake/route', (_) {
          entered.complete();
          return _delayedRoute(reply);
        });
        final request = persisted.travel('lake', from, ownerId: guestUserId);
        await entered.future;
        final session = (container.read(
          sessionControllerProvider.notifier,
        ) as _LocalSession)..replace(const SignedOut());
        expect(container.read(favoritesOwnerProvider), isNull);
        await db.clearAll();
        await db
            .into(db.syncState)
            .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
        session.replace(const Guest());
        expect(container.read(favoritesOwnerProvider), guestUserId);
        reply.complete();
        await request;
        expect(await db.select(db.waterbodyTravelSnapshots).get(), isEmpty);
      },
    );
    test(
      'explicit owner needs an active matching local session before HTTP',
      () async {
        await db.delete(db.syncState).go();
        await expectLater(
          repo.travel('lake', from, ownerId: guestUserId),
          throwsA(isA<AppFailure>()),
        );
        expect(adapter.requests, isEmpty);
      },
    );
    WaterbodyFacts sectionFacts() => WaterbodyFacts(
      summary: const WaterbodySummary(
        id: 'river',
        name: 'River',
        distanceM: null,
      ),
      depths: const WaterbodyDepths(
        mode: DepthMode.none,
        meanDepthM: null,
        meanDepthModelled: false,
        deepestMinM: null,
        deepestMaxM: null,
        attributions: [],
        zones: {'type': 'FeatureCollection', 'features': <Object?>[]},
      ),
      details: const WaterbodyDetails(
        kind: WaterbodyKind.river,
        areaM2: null,
        centroidLatitude: 62,
        centroidLongitude: 27.5,
      ),
      fetchedAt: now,
      section: west,
    );

    test(
      'late private section weather after logout cannot recreate the point',
      () async {
        final entered = Completer<void>();
        final reply = Completer<void>();
        adapter.on('GET', '/weather/forecast', (_) {
          entered.complete();
          return _delayedData(reply, {'data': forecastData()});
        });
        final original = sectionFacts();
        final request = repo.refreshWeather(original);
        await entered.future;
        owner = null;
        await db.clearAll();
        reply.complete();
        expect(await request, same(original));
        expect(await db.select(db.weatherSnapshots).get(), isEmpty);
      },
    );
    test(
      'late private section weather after account change remains historical',
      () async {
        final entered = Completer<void>();
        final reply = Completer<void>();
        adapter.on('GET', '/weather/forecast', (_) {
          entered.complete();
          return _delayedData(reply, {'data': forecastData()});
        });
        final original = sectionFacts();
        final request = repo.refreshWeather(original);
        await entered.future;
        owner = 'account-b';
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'account',
                value: jsonEncode({'id': owner}),
              ),
            );
        reply.complete();
        expect(await request, same(original));
        expect(await db.select(db.weatherSnapshots).get(), isEmpty);
      },
    );
    test(
      'late private section weather does not access a disposed database',
      () async {
        final entered = Completer<void>();
        final reply = Completer<void>();
        adapter.on('GET', '/weather/forecast', (_) {
          entered.complete();
          return _delayedData(reply, {'data': forecastData()});
        });
        final original = sectionFacts();
        final request = repo.refreshWeather(original);
        await entered.future;
        repo.dispose();
        await db.close();
        closed = true;
        reply.complete();
        expect(await request, same(original));
      },
    );
    test(
      'generation cancels section weather when guest fingerprint repeats',
      () async {
        final entered = Completer<void>();
        final reply = Completer<void>();
        adapter.on('GET', '/weather/forecast', (_) {
          entered.complete();
          return _delayedData(reply, {'data': forecastData()});
        });
        final original = sectionFacts();
        final request = repo.refreshWeather(original);
        await entered.future;
        repo.invalidateSession();
        await db.clearAll();
        await db
            .into(db.syncState)
            .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
        reply.complete();
        expect(await request, same(original));
        expect(await db.select(db.weatherSnapshots).get(), isEmpty);
      },
    );
    test(
      'watchWaterbody reads SQLite and tracks separate river weather only',
      () async {
        final geometry = {
          'type': 'LineString',
          'coordinates': [
            [27.0, 62.0],
            [28.0, 62.0],
          ],
        };
        await db
            .into(db.waterbodyCards)
            .insert(
              WaterbodyCardsCompanion.insert(
                id: 'river',
                name: const Value('River'),
                outline: jsonEncode(geometry),
                minLatitude: 62,
                maxLatitude: 62,
                minLongitude: 27,
                maxLongitude: 28,
                details: Value(
                  jsonEncode({
                    'kind': 'river',
                    'centroid': {'latitude': 62, 'longitude': 27.5},
                  }),
                ),
                depths: jsonEncode({
                  'mode': 'C',
                  'zones': {
                    'type': 'FeatureCollection',
                    'features': <Object?>[],
                  },
                }),
                fetchedAt: now,
                viewedAt: now,
              ),
            );
        await db
            .into(db.weatherSnapshots)
            .insert(
              WeatherSnapshotsCompanion.insert(
                kind: 'river-weather/62.0/27.1',
                latitude: 62,
                longitude: 27.1,
                payload: jsonEncode(forecastData()),
                fetchedAt: now,
              ),
            );
        final first = await repo.watchWaterbody('river', section: west).first;
        expect(first!.section, west);
        expect(first.weather, isNotNull);
        expect(
          (await repo.watchWaterbody('river', section: east).first)!.weather,
          isNull,
        );
        expect((await repo.watchWaterbody('river').first)!.section, isNull);
        final updated = repo
            .watchWaterbody('river', section: east)
            .firstWhere((facts) => facts?.weather != null);
        await db
            .into(db.weatherSnapshots)
            .insert(
              WeatherSnapshotsCompanion.insert(
                kind: 'river-weather/62.0/27.8',
                latitude: 62,
                longitude: 27.8,
                payload: jsonEncode(forecastData()),
                fetchedAt: now,
              ),
            );
        expect((await updated)!.weatherFetchedAt, now);
        expect(adapter.requests, isEmpty);
      },
    );
  });
}
