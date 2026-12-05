import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/public_http_client.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/home/data/suggestions_repository.dart';
import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/domain/waterbody_names.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/network/fake_adapter.dart';
import 'waterbody_names_test.dart' show namedWaterbody;

Map<String, Object?> namedDetails({bool legacy = false, bool empty = false}) =>
    {
      'auto_completion_boundary': null,
      ...namedWaterbody(),
      if (empty) 'names': <String, Object?>{},
      if (empty) 'name_sources': <String, Object?>{},
      'kind': 'lake',
      'centroid': {'latitude': 50.0, 'longitude': 20.0},
      'geometry': {
        'type': 'MultiPolygon',
        'coordinates': [
          [
            [
              [19.9, 49.9],
              [20.1, 49.9],
              [20.1, 50.1],
              [19.9, 50.1],
              [19.9, 49.9],
            ],
          ],
        ],
      },
    }..removeWhere(
      (key, _) => legacy && ['names', 'name_sources'].contains(key),
    );

void main() {
  final now = DateTime.utc(2026, 12, 3, 12);
  const point = GridPoint(50, 20);
  final id = namedWaterbody()['id']! as String;
  late Directory directory;
  late AppDatabase db;
  late FakeAdapter http;
  late ApiClient api;
  late PublicHttpClient publicHttp;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('waterbody-names-test-');
    db = AppDatabase(NativeDatabase(File('${directory.path}/cache.sqlite')));
    http = FakeAdapter();
    api = ApiClient(Dio()..httpClientAdapter = http);
    publicHttp = PublicHttpClient(
      const AppEnvironment(env: AppEnv.dev, apiBaseUrl: 'http://test/api/v1'),
      adapter: http,
    );
  });
  tearDown(() async {
    publicHttp.close();
    await db.close();
    directory.deleteSync(recursive: true);
  });

  void serve(Map<String, Object?> data) {
    http
      ..on(
        'GET',
        '/waterbodies/nearby',
        (_) => json(200, {
          'data': [data],
        }),
      )
      ..on('GET', '/waterbodies/$id', (_) => json(200, {'data': data}))
      ..on(
        'GET',
        '/waterbodies/$id/depths',
        (_) => json(200, {
          'data': {
            'mode': 'C',
            'zones': {'type': 'FeatureCollection', 'features': <Object?>[]},
          },
        }),
      );
  }

  test('source variant or original only, with immutable provenance', () {
    final wire = namedWaterbody();
    final names = WaterbodyNames.fromJson(wire);
    expect(names.resolve('Original', 'ru_RU'), 'Название из источника');
    expect(names.sources['ru']!.record, 'way:123');
    expect(names.sources['ru']!.licence, 'ODbL-1.0');
    expect(() => names.values['ru'] = 'invented', throwsUnsupportedError);
    final noRussian = WaterbodyNames.fromJson({
      ...wire,
      'names': {...wire['names']! as Map<String, Object?>, 'ru': null},
    });
    expect(noRussian.resolve('Original', 'ru'), 'Original');
    expect(noRussian.resolve(null, 'ru'), isNull);
    expect(noRussian.resolve('Original', 'fr'), 'Original');
    expect(
      WaterbodyNames.fromJson({'names': <String, Object?>{}}).projected,
      isTrue,
    );
    expect(WaterbodyNames.fromJson({}).projected, isFalse);
    expect(
      () => WaterbodyNames.fromJson({
        'names': {'ru': 'Unsupported alias'},
      }),
      throwsFormatException,
    );
  });

  test(
    'relaunch reads names in every locale offline and keeps historical names',
    () async {
      serve(namedDetails());
      final nearby = SuggestionsRepository(
        db,
        api,
        publicHttp,
        clock: () => now,
      );
      final map = MapRepository(db, api, clock: () => now);
      await nearby.refresh(point);
      await map.fetchAt(50, 20);
      final favorites = FavoritesRepository(db, SyncQueue(db), () {});
      await favorites.setFavorite(
        'guest',
        waterbodyId: id,
        favorite: true,
        name: 'Original saved name',
        latitude: 50,
        longitude: 20,
      );
      await db
          .into(db.syncState)
          .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
      final sessions = FishingSessionRepository(
        db,
        isOwner: (_) => true,
        epoch: () => 1,
        clock: () => now,
      );
      await sessions.startOrResume(
        'guest',
        FishingStartInput(
          placeName: 'Original saved fishing place',
          waterbodyId: id,
        ),
      );
      sessions.dispose();
      map.dispose();
      await db.close();
      db = AppDatabase(NativeDatabase(File('${directory.path}/cache.sqlite')));
      http.requests.clear();
      http.routes.clear();
      final restoredNearby = SuggestionsRepository(
        db,
        api,
        publicHttp,
        clock: () => now,
      );
      final restoredMap = MapRepository(db, api, clock: () => now);
      final restoredFavorites = FavoritesRepository(db, SyncQueue(db), () {});
      final restoredSessions = FishingSessionRepository(
        db,
        isOwner: (_) => true,
        epoch: () => 1,
        clock: () => now,
      );
      for (final entry
          in (namedWaterbody()['names']! as Map<String, Object?>).entries) {
        final card = await restoredMap.watchWaterbody(id).first;
        final list = await restoredNearby.watch('guest').first;
        final favorite = await restoredFavorites.watch('guest').first;
        expect(card!.summary.localizedName(entry.key), entry.value);
        expect(list.single.localizedName(entry.key), entry.value);
        expect(favorite.single.localizedName(entry.key), entry.value);
        expect(card.summary.name, 'Original source name');
        expect(favorite.single.name, 'Original saved name');
      }
      final session = (await restoredSessions.watchAll('guest').first).single;
      expect(session.input.placeName, 'Original saved fishing place');
      expect(http.requests, isEmpty);
      restoredMap.dispose();
      restoredSessions.dispose();
    },
  );

  test('legacy boundary refreshes once; unavailable does not loop', () async {
    final repo = MapRepository(db, api, clock: () => now);
    final legacy = namedDetails(empty: true)
      ..remove('auto_completion_boundary');
    serve(legacy);
    await repo.fetchAt(50, 20);
    expect((await repo.watchWaterbody(id).first)!.isStale(now), isTrue);
    serve({
      ...namedDetails(empty: true),
      'auto_completion_boundary': {'status': 'unavailable'},
    });
    for (var open = 0; open < 2; open++) {
      final saved = (await repo.watchWaterbody(id).first)!;
      if (saved.isStale(now)) await repo.fetchAt(50, 20);
    }
    expect((await repo.watchWaterbody(id).first)!.isStale(now), isFalse);
    expect(
      http.requests.where((r) => r.path == '/waterbodies/$id'),
      hasLength(2),
    );
    repo.dispose();
  });

  test('fresh v1 nearby upgrades once; v2 empty names does not loop', () async {
    await db
        .into(db.weatherSnapshots)
        .insert(
          WeatherSnapshotsCompanion.insert(
            kind: SuggestionsRepository.kind,
            latitude: 50,
            longitude: 20,
            payload: jsonEncode({
              'items': [namedDetails(legacy: true)],
            }),
            fetchedAt: now,
          ),
        );
    serve(namedDetails(empty: true));
    final repo = SuggestionsRepository(db, api, publicHttp, clock: () => now);
    await repo.refresh(point);
    expect(http.requests, hasLength(1));
    await repo.refresh(point);
    expect(http.requests, hasLength(1));
    expect(
      (await repo.watch(null).first).single.localizedName('ru'),
      'Original source name',
    );
  });

  test(
    'v1 map details upgrades in normal stale lifecycle, empty v2 stays fresh',
    () async {
      final repo = MapRepository(db, api, clock: () => now);
      serve(namedDetails(legacy: true));
      await repo.fetchAt(50, 20);
      expect((await repo.watchWaterbody(id).first)!.isStale(now), isTrue);
      serve(namedDetails(empty: true));
      for (var launch = 0; launch < 2; launch++) {
        final cached = await repo.watchWaterbody(id).first;
        if (cached!.isStale(now)) await repo.fetchAt(50, 20);
      }
      expect((await repo.watchWaterbody(id).first)!.isStale(now), isFalse);
      expect(
        http.requests.where((request) => request.path == '/waterbodies/$id'),
        hasLength(2),
      );
      repo.dispose();
    },
  );
}
