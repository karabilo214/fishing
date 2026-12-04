import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/relief/data/relief_repository.dart';
import 'package:fishtactix/features/relief/domain/relief_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/network/fake_adapter.dart';
import 'relief_fixtures.dart';

void main() {
  late AppDatabase db;
  late FakeAdapter adapter;
  late ReliefRepository repo;
  late Map<String, Object?> response;
  const body = 'abcdef00-0000-4000-8000-000000000001';
  const dataset = 'syke-depth-areas';
  final now = DateTime.utc(2026, 12, 4, 13);
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    adapter = FakeAdapter();
    response = reliefResponse(body, dataset);
    adapter.on(
      'GET',
      '/waterbodies/$body/relief/$dataset',
      (_) => json(200, {'data': response}),
    );
    repo = ReliefRepository(
      db,
      ApiClient(
        Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
          ..httpClientAdapter = adapter,
      ),
      clock: () => now,
    );
  });
  tearDown(() => db.close());

  test('reads SQLite and reopens a dated copy without HTTP', () async {
    expect(await repo.watch(body, dataset).first, isNull);
    expect(adapter.requests, isEmpty);
    await repo
        .refresh(body.toUpperCase(), dataset)
        .timeout(const Duration(seconds: 5));
    final saved = await repo.watch(body, dataset).first;
    expect(saved!.checkedAt, now);
    expect(saved.status, 'current');
    final reopened = ReliefRepository(db, ApiClient(Dio()));
    expect(
      (await reopened.watch(body, dataset).first)!.revision,
      saved.revision,
    );
    expect(await repo.watch(body, 'another-source').first, isNull);
    expect(adapter.requests.length, 1);
  });

  test('deduplicates refreshes and keeps the last copy offline', () async {
    await Future.wait([
      repo.refresh(body, dataset),
      repo.refresh(body, dataset),
    ]);
    expect(adapter.requests.length, 1);
    adapter.on(
      'GET',
      '/waterbodies/$body/relief/$dataset',
      (options) => throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      ),
    );
    await expectLater(
      repo.refresh(body, dataset),
      throwsA(isA<NetworkFailure>()),
    );
    expect((await repo.watch(body, dataset).first)!.artifact, isNotNull);
    expect((await repo.watch(body, dataset).first)!.checkedAt, now);
  });

  for (final status in ReliefSnapshot.states.where((s) => s != 'current')) {
    test('confirmed $status replaces cached geometry', () async {
      adapter.on(
        'GET',
        '/waterbodies/$body/relief/$dataset/pages',
        (_) => json(200, {
          'data': reliefPage(reliefResponse(body, dataset, status: status)),
        }),
      );
      await repo.refresh(body, dataset);
      response = reliefResponse(body, dataset, status: status);
      await repo.refresh(body, dataset);
      final saved = await repo.watch(body, dataset).first;
      expect(saved!.status, status);
      expect(saved.artifact, isNull);
    });
  }

  test(
    'refuses foreign scope invalid coordinates and geometry in stale responses',
    () async {
      await repo.refresh(body, dataset);
      response = reliefResponse('foreign', dataset);
      await expectLater(repo.refresh(body, dataset), throwsFormatException);
      response = reliefResponse(body, dataset);
      final artifact = response['artifact']! as Map<String, Object?>;
      final features =
          (artifact['feature_collection']! as Map<String, Object?>)['features']!
              as List<Object?>;
      (features.single! as Map<String, Object?>)['geometry'] = {
        'type': 'LineString',
        'coordinates': [
          [999, 61],
          [24, 61],
        ],
      };
      await expectLater(repo.refresh(body, dataset), throwsFormatException);
      response = reliefResponse(body, dataset)..['status'] = 'stale';
      await expectLater(repo.refresh(body, dataset), throwsFormatException);
      expect((await repo.watch(body, dataset).first)!.status, 'current');
    },
  );

  test('removes deleted data and rejects local corruption', () async {
    await repo.refresh(body, dataset);
    await db.customStatement(
      "UPDATE relief_snapshot_caches SET payload = '{}' WHERE waterbody_id = ?",
      [body],
    );
    await expectLater(repo.watch(body, dataset).first, throwsFormatException);
    await repo.refresh(body, dataset);
    adapter.on(
      'GET',
      '/waterbodies/$body/relief/$dataset',
      (_) =>
          json(404, {'code': 'not_found', 'title': 'Not found', 'status': 404}),
    );
    await expectLater(repo.refresh(body, dataset), throwsA(isA<ApiFailure>()));
    expect(await repo.watch(body, dataset).first, isNull);
  });
  test(
    'refreshes only listed measured sources and clears disappeared sources',
    () async {
      const second = 'other-measured';
      adapter.on(
        'GET',
        '/waterbodies/$body/relief/$second',
        (_) => json(200, {'data': reliefResponse(body, second)}),
      );
      await repo.refreshMeasuredSources(
        body,
        reliefDepthContext(body, [dataset, dataset, second]),
      );
      expect(adapter.requests.length, 2);
      expect((await repo.watch(body, dataset).first)!.artifact, isNotNull);
      expect((await repo.watch(body, second).first)!.artifact, isNotNull);
      await expectLater(
        repo.refreshMeasuredSources(body, reliefDepthContext('foreign', [])),
        throwsFormatException,
      );
      expect((await repo.watch(body, dataset).first)!.artifact, isNotNull);
      await repo.refreshMeasuredSources(
        body,
        reliefDepthContext(body, [dataset]),
      );
      expect(await repo.watch(body, second).first, isNull);
      await repo.refreshMeasuredSources(
        body,
        reliefDepthContext(body, [], mode: 'B'),
      );
      expect(await repo.watch(body, dataset).first, isNull);
      final count = adapter.requests.length;
      await repo.refreshMeasuredSources(
        body,
        reliefDepthContext(body, [], mode: 'C'),
      );
      expect(adapter.requests.length, count);
    },
  );

  test(
    'a late reply cannot restore geometry after measured coverage disappears',
    () async {
      final started = Completer<void>();
      final reply = Completer<void>();
      adapter.on('GET', '/waterbodies/$body/relief/$dataset', (_) {
        started.complete();
        return delayedRelief(reply, {'data': response});
      });
      final pending = repo.refresh(body, dataset);
      await started.future;
      await repo.refreshMeasuredSources(
        body,
        reliefDepthContext(body, [], mode: 'C'),
      );
      reply.complete();
      await pending;
      expect(await repo.watch(body, dataset).first, isNull);
    },
  );

  test('a newer source check retries after a late failed request', () async {
    final started = Completer<void>();
    final reply = Completer<void>();
    var calls = 0;
    adapter.on('GET', '/waterbodies/$body/relief/$dataset', (_) {
      calls++;
      if (calls == 1) {
        started.complete();
        return delayedRelief(reply, {
          'status': 404,
          'code': 'not_found',
          'title': 'Not found',
        }, status: 404);
      }
      return json(200, {'data': response});
    });
    final pending = repo.refresh(body, dataset);
    final oldFailure = expectLater(pending, throwsA(isA<ApiFailure>()));
    await started.future;
    final fresh = repo.refreshMeasuredSources(
      body,
      reliefDepthContext(body, [dataset]),
    );
    reply.complete();
    await Future.wait([oldFailure, fresh]);
    expect(calls, 2);
    expect((await repo.watch(body, dataset).first)!.status, 'current');
  });

  test('bounds the public cache and keeps the newest checked entry', () async {
    var time = now;
    final limited = ReliefRepository(
      db,
      ApiClient(
        Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
          ..httpClientAdapter = adapter,
      ),
      clock: () => time,
    );
    for (var i = 0; i <= ReliefRepository.savedLimit; i++) {
      final id = 'source-$i';
      adapter.on(
        'GET',
        '/waterbodies/$body/relief/$id',
        (_) => json(200, {'data': reliefResponse(body, id)}),
      );
      await limited.refresh(body, id);
      time = time.add(const Duration(seconds: 1));
    }
    expect(
      await db.select(db.reliefSnapshotCaches).get(),
      hasLength(ReliefRepository.savedLimit),
    );
    expect(await limited.watch(body, 'source-0').first, isNull);
    expect(
      (await limited
              .watch(body, 'source-${ReliefRepository.savedLimit}')
              .first)!
          .artifact,
      isNotNull,
    );
  });
  test(
    'one failed measured source does not prevent the remaining source refresh',
    () async {
      const failed = 'a-unavailable';
      adapter.on(
        'GET',
        '/waterbodies/$body/relief/$failed',
        (options) => throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        ),
      );
      await repo.refreshMeasuredSources(
        body,
        reliefDepthContext(body, [failed, dataset]),
      );
      expect((await repo.watch(body, dataset).first)!.artifact, isNotNull);
      expect(await repo.watch(body, failed).first, isNull);
      expect(adapter.requests.length, 2);
    },
  );
  test(
    'accepts v2 depth class candidates without promoting them to verified pits',
    () async {
      response = reliefResponse(body, dataset);
      final artifact = response['artifact']! as Map<String, Object?>;
      artifact['schema_version'] = 'measured-relief-artifact/v2';
      artifact['topology_version'] = 'measured-relief-topology/v2';
      final features =
          (artifact['feature_collection']! as Map<String, Object?>)['features']!
              as List<Object?>;
      final feature = features.single! as Map<String, Object?>;
      feature['geometry'] = {
        'type': 'MultiPolygon',
        'coordinates': [
          [
            [
              [24, 61],
              [24.01, 61],
              [24.01, 61.01],
              [24, 61],
            ],
          ],
        ],
      };
      final properties = feature['properties']! as Map<String, Object?>;
      properties['kind'] = 'local_deeper_class_candidate';
      properties['basis'] = 'interval_class_order';
      properties['zone'] = 'source:a';
      properties['minimum_relief_m'] = 0.0;
      properties['depth_interval'] = {
        'id': 'source:a',
        'depth_min_m': 1.5,
        'depth_max_m': 3.0,
      };
      await repo.refresh(body, dataset);
      final saved = await repo.watch(body, dataset).first;
      expect(saved!.artifact!['schema_version'], 'measured-relief-artifact/v2');
      properties['minimum_relief_m'] = 1;
      await expectLater(repo.refresh(body, dataset), throwsFormatException);
      expect((await repo.watch(body, dataset).first)!.revision, saved.revision);
    },
  );
}
