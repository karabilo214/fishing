import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/relief/data/relief_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/network/fake_adapter.dart';
import 'relief_fixtures.dart'
    show delayedRelief, reliefDepthContext, reliefResponse;

void main() {
  const body = 'abcdef00-0000-4000-8000-000000000001';
  const dataset = 'syke-depth-areas';
  late AppDatabase db;
  late FakeAdapter adapter;
  late ApiClient api;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    adapter = FakeAdapter()
      ..on(
        'GET',
        '/waterbodies/$body',
        (_) => json(200, {
          'data': {
            'id': body,
            'name': 'Synthetic lake',
            'kind': 'lake',
            'centroid': {'latitude': 61.005, 'longitude': 24.005},
            'geometry': {
              'type': 'Polygon',
              'coordinates': [
                [
                  [24.0, 61.0],
                  [24.01, 61.0],
                  [24.01, 61.01],
                  [24.0, 61.01],
                  [24.0, 61.0],
                ],
              ],
            },
          },
        }),
      )
      ..on(
        'GET',
        '/waterbodies/$body/depths',
        (_) => json(200, {
          'data': reliefDepthContext(body, [dataset]),
        }),
      );
    api = ApiClient(
      Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
  });
  tearDown(() => db.close());

  test(
    'saves the card before background relief and never blocks opening on it',
    () async {
      final started = Completer<void>();
      final reply = Completer<void>();
      final ready = Completer<void>();
      final relief = ReliefRepository(db, api);
      final map = MapRepository(
        db,
        api,
        refreshRelief: (id, depths) async {
          expect((await db.select(db.waterbodyCards).get()).single.id, body);
          try {
            await relief.refreshMeasuredSources(id, depths);
          } finally {
            ready.complete();
          }
        },
      );
      addTearDown(map.dispose);
      adapter.on('GET', '/waterbodies/$body/relief/$dataset', (_) {
        started.complete();
        return delayedRelief(reply, {'data': reliefResponse(body, dataset)});
      });
      final facts = await map
          .fetchAt(
            61.005,
            24.005,
            candidate: const WaterbodySummary(
              id: body,
              name: 'Synthetic',
              distanceM: 0,
            ),
          )
          .timeout(const Duration(seconds: 5));
      expect(facts!.summary.id, body);
      await started.future;
      expect(reply.isCompleted, isFalse);
      expect(await relief.watch(body, dataset).first, isNull);
      reply.complete();
      await ready.future;
      expect((await relief.watch(body, dataset).first)!.artifact, isNotNull);
      expect((await map.watchWaterbody(body).first)!.summary.id, body);
    },
  );

  test(
    'optional relief failure does not invalidate the saved waterbody',
    () async {
      final ready = Completer<void>();
      final map = MapRepository(
        db,
        api,
        refreshRelief: (_, _) async {
          try {
            throw const FormatException('Invalid optional relief');
          } finally {
            ready.complete();
          }
        },
      );
      addTearDown(map.dispose);
      final facts = await map.fetchAt(
        61.005,
        24.005,
        candidate: const WaterbodySummary(
          id: body,
          name: 'Synthetic',
          distanceM: 0,
        ),
      );
      await ready.future;
      expect(facts, isNotNull);
      expect((await map.watchWaterbody(body).first)!.summary.id, body);
    },
  );
}
