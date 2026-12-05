import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/public_http_client.dart';
import 'package:fishtactix/features/bite_index/domain/waterbody_activity.dart';
import 'package:fishtactix/features/home/data/suggestions_repository.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/map/presentation/map_focus.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/network/fake_adapter.dart';
import '../weather/weather_fixtures.dart';

SuggestedWaterbody lake(
  String id, {
  double? distance,
  bool favorite = false,
  double? lat,
  double? lon,
}) => SuggestedWaterbody(
  id: id,
  name: id,
  kind: 'lake',
  areaM2: 1000000,
  latitude: lat,
  longitude: lon,
  distanceM: distance,
  favorite: favorite,
);

void main() {
  WaterbodyActivity activity(
    double index, {
    bool regional = false,
    double? completeness,
    DateTime? updatedAt,
  }) => WaterbodyActivity(
    species: 'Esox lucius',
    index: index,
    regional: regional,
    completeness: completeness,
    forecastUpdatedAt: updatedAt,
  );

  test('highest displayed activity outranks distance and unknown values', () {
    final near = lake('near', distance: 10);
    final far = lake('far', distance: 9000);
    final unknown = lake('unknown', distance: 5);
    expect(
      rankByActivity(
        [unknown, near, far],
        {'near': activity(50), 'far': activity(85)},
      ).items.map((w) => w.id),
      ['far', 'near', 'unknown'],
    );
    expect(
      rankByActivity(
        [far, near],
        {'near': activity(50.1), 'far': activity(50.2)},
      ).items.map((w) => w.id),
      ['near', 'far'],
    );
  });

  test(
    'equal indices prefer local evidence, completeness and forecast freshness',
    () {
      final old = DateTime.utc(2026, 12, 4);
      final recent = DateTime.utc(2026, 12, 5);
      final ranking = rankByActivity(
        [
          lake('regional', distance: 100),
          lake('incomplete', distance: 200),
          lake('older', distance: 300),
          lake('fresh', distance: 400),
        ],
        {
          'regional': activity(
            70,
            regional: true,
            completeness: 1,
            updatedAt: recent,
          ),
          'incomplete': activity(70, completeness: 0.5, updatedAt: recent),
          'older': activity(70, completeness: 0.75, updatedAt: old),
          'fresh': activity(70, completeness: 0.75, updatedAt: recent),
        },
      );
      expect(ranking.items.map((water) => water.id), [
        'fresh',
        'older',
        'incomplete',
        'regional',
      ]);
      expect(ranking.recommendFirst, isTrue);
    },
  );

  test('distance resolves a tie without making a recommendation', () {
    final near = lake('near', distance: 300);
    final far = lake('far', distance: 500);
    final ranking = rankByActivity(
      [far, near],
      {'near': activity(80.1), 'far': activity(80.4)},
    );
    expect(ranking.items.first, near);
    expect(ranking.recommendFirst, isFalse);
    expect(rankByActivity([far, near], {}).recommendFirst, isFalse);
  });

  test('home retains source mean depth when a nearby lake is a favourite', () {
    final source = SuggestedWaterbody.fromJson({
      'id': 'depth-lake',
      'name': 'Lake',
      'depth_avg': {'value_m': 9.5, 'status': 'modelled'},
    });
    expect(source.meanDepthM, 9.5);
    final chosen = suggest(
      nearby: [source],
      favorites: [lake('depth-lake', favorite: true, lat: 64.2, lon: 27.8)],
      from: (64.2, 27.8),
    );
    expect(chosen.single.meanDepthM, 9.5);
  });

  group('suggest', () {
    test('offers a near favourite first and a far one after the nearby', () {
      final list = suggest(
        nearby: [lake('b', distance: 3000), lake('a', distance: 800)],
        favorites: [
          lake('far', favorite: true, lat: 64, lon: 28),
          lake('fav', favorite: true, lat: 61.05, lon: 24),
        ],
        from: (61.0, 24.0),
      );
      expect(list.map((w) => w.id), ['fav', 'a', 'b', 'far']);
      expect(list.first.favorite, isTrue);
      expect(list.first.distanceM, closeTo(5560, 50));
    });

    test('a favourite that is also nearby is listed once, as favourite', () {
      final list = suggest(
        nearby: [lake('a', distance: 800)],
        favorites: [lake('a', favorite: true, lat: 61, lon: 24)],
        from: (61.0, 24.0),
      );
      expect(list, hasLength(1));
      expect(list.single.favorite, isTrue);
      expect(list.single.distanceM, 800);
      expect(list.single.kind, 'lake');
    });
  });

  group('SuggestionsRepository', () {
    late AppDatabase db;
    late FakeAdapter adapter;
    late DateTime now;
    late SuggestionsRepository repo;
    const point = GridPoint(61, 24);

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      adapter = FakeAdapter()
        ..on('GET', '/waterbodies/nearby', (_) => json(200, nearbyData()))
        ..on('GET', nearImageUrl, pictureResponse);
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter;
      now = DateTime(2026, 12, 1, 9);
      final publicHttp = PublicHttpClient(
        const AppEnvironment(env: AppEnv.dev, apiBaseUrl: 'http://test/api/v1'),
        adapter: adapter,
      );
      addTearDown(publicHttp.close);
      repo = SuggestionsRepository(
        db,
        ApiClient(dio),
        publicHttp,
        clock: () => now,
      );
    });

    tearDown(() => db.close());

    test('keeps the nearest without outlines and refreshes daily', () async {
      await repo.refresh(point);
      expect(adapter.requests.first.queryParameters, {
        'lat': 61.0,
        'lon': 24.0,
        'radius_m': 25000,
        'limit': 30,
      });
      final row = await db.select(db.weatherSnapshots).getSingle();
      expect(row.payload, isNot(contains('geometry')));
      expect(
        (jsonDecode(row.payload) as Map<String, Object?>)['items'],
        hasLength(2),
      );

      now = now.add(const Duration(hours: 5));
      await repo.refresh(point);
      // The list and its one picture; nothing again within a day.
      expect(adapter.requests.map((r) => r.path), [
        '/waterbodies/nearby',
        nearImageUrl,
      ]);
      await repo.refresh(const GridPoint(61.5, 24));
      // A new place: a new list, but the cached picture is not fetched again.
      expect(adapter.requests, hasLength(3));

      final list = await repo.watch(null).first;
      expect(list.map((w) => w.id), ['w-near', 'w-far']);
      expect(list.first.image!.attribution, contains('CC BY-SA 3.0'));
      expect(list.last.image, isNull);
      expect(list.last.outline.single, hasLength(5));
    });

    test(
      'keeps pictures of the current list only, works without them',
      () async {
        await repo.refresh(point);
        expect(await repo.watchImage(nearImageUrl).first, pictureBytes);

        adapter.on(
          'GET',
          '/waterbodies/nearby',
          (_) => json(200, {
            'data': [(nearbyData()['data']! as List<Object?>).first],
          }),
        );
        await repo.refresh(point, force: true);
        expect(await db.select(db.cachedImages).get(), isEmpty);

        // A picture that cannot be fetched leaves the card with its silhouette.
        adapter.routes.remove('GET $nearImageUrl');
        adapter.on(
          'GET',
          '/waterbodies/nearby',
          (_) => json(200, nearbyData()),
        );
        await repo.refresh(point, force: true);
        expect(await repo.watchImage(nearImageUrl).first, isNull);
        expect(await repo.watch(null).first, hasLength(2));
      },
    );

    test("lists the owner's favourites with the nearby", () async {
      await repo.refresh(point);
      await db
          .into(db.favoriteWaterbodies)
          .insert(
            FavoriteWaterbodiesCompanion.insert(
              userId: 'guest',
              waterbodyId: 'w-fav',
              name: const Value('Näsijärvi'),
              latitude: const Value(61.1),
              longitude: const Value(24),
              addedAt: now,
            ),
          );
      final list = await repo.watch('guest').first;
      expect(list.first.id, 'w-fav');
      expect(list.first.favorite, isTrue);
      expect(await repo.watch('other').first, hasLength(2));
    });
  });

  test('the map takes a focus request once', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(mapFocusProvider.notifier).request = const MapFocus(61, 24);
    final taken = container.read(mapFocusProvider.notifier).take();
    expect(taken?.latitude, 61);
    expect(container.read(mapFocusProvider.notifier).take(), isNull);
  });
}
