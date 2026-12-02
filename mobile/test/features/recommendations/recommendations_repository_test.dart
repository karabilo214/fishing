import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/network/fake_adapter.dart';
import 'recommendation_fixtures.dart';

void main() {
  late AppDatabase db;
  late FakeAdapter adapter;
  late RecommendationsRepository repo;
  String? owner;
  var databaseClosed = false;
  final now = DateTime.utc(2026, 12, 2, 12);
  const scope = RecommendationScope(
    userId: testOwner,
    waterbodyId: testWaterbody,
    date: '2026-12-02',
    timezone: 'UTC',
    language: 'en',
  );

  setUp(() async {
    databaseClosed = false;
    db = AppDatabase(NativeDatabase.memory());
    adapter = FakeAdapter();
    owner = testOwner;
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': testOwner, 'email_verified': true}),
          ),
        );
    final api = ApiClient(
      Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
    repo = RecommendationsRepository(
      db,
      api,
      isOwner: (id) => owner == id,
      clock: () => now,
    );
  });
  tearDown(() async {
    repo.dispose();
    if (!databaseClosed) await db.close();
  });

  test('reads a validated delivery from the local database, '
      'with its effective source bound', () async {
    adapter.on(
      'GET',
      '/recommendations',
      (_) => json(200, {'data': delivery()}),
    );
    await repo.refresh(scope);
    final saved = await repo.watch(scope).first;
    expect(saved.answer!.advice.single.confidence, .65);
    expect(saved.isCurrent(now), isTrue);
    expect(saved.isCurrent(DateTime.utc(2026, 12, 2, 13)), isFalse);
    expect(adapter.requests.single.queryParameters, scope.query);
    expect(
      adapter.requests.single.headers['X-Account-Scope'],
      sha256.convert(utf8.encode(testOwner)).toString(),
    );
    expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
  });

  test('retains a saved answer when current cache is empty or '
      'the connection fails', () async {
    adapter.on(
      'GET',
      '/recommendations',
      (_) => json(200, {'data': delivery()}),
    );
    await repo.refresh(scope);
    adapter.on('GET', '/recommendations', (_) => json(200, {'data': null}));
    await repo.refresh(scope);
    expect((await repo.watch(scope).first).answer, isNotNull);
    expect((await repo.watch(scope).first).confirmedCurrent, isFalse);
    adapter.routes.clear();
    await expectLater(repo.refresh(scope), throwsA(isA<AppFailure>()));
    expect((await repo.watch(scope).first).answer, isNotNull);
  });

  test(
    'refuses all reads, requests and resumes for a guest or a different owner',
    () async {
      owner = null;
      await expectLater(repo.refresh(scope), throwsA(isA<ApiFailure>()));
      await expectLater(repo.request(scope), throwsA(isA<ApiFailure>()));
      await expectLater(repo.resume(scope), throwsA(isA<ApiFailure>()));
      owner = 'different-owner';
      await expectLater(repo.request(scope), throwsA(isA<ApiFailure>()));
      expect(adapter.requests, isEmpty);
      expect(await db.select(db.recommendationRequests).get(), isEmpty);
    },
  );

  test('requires a locally confirmed account even when a stale '
      'UI reports signed in', () async {
    await db.clearAll();
    await expectLater(repo.request(scope), throwsA(isA<ApiFailure>()));
    expect(adapter.requests, isEmpty);
  });

  test('persists an explicit key before network IO and never '
      'automatically retries an unknown POST', () async {
    await expectLater(repo.request(scope), throwsA(isA<AppFailure>()));
    final first = (await db.select(db.recommendationRequests).get()).single;
    expect(first.phase, RecommendationRequestPhase.waiting);
    expect(
      first.requestKey,
      adapter.requests.single.headers['Idempotency-Key'],
    );
    await repo.resume(scope);
    expect(adapter.requests, hasLength(1));
    adapter.on(
      'POST',
      '/recommendations/generate',
      (_) => json(202, {'data': operation('pending')}),
    );
    await repo.request(scope);
    expect(adapter.requests.last.headers['Idempotency-Key'], first.requestKey);
    final row = (await db.select(db.recommendationRequests).get()).single;
    expect(row.operationId, testOperation);
    expect(row.phase, RecommendationRequestPhase.queued);
  });

  test(
    'polls an existing operation without another POST and records its receipt',
    () async {
      adapter
        ..on(
          'POST',
          '/recommendations/generate',
          (_) => json(202, {'data': operation('pending')}),
        )
        ..on(
          'GET',
          '/operations/$testOperation',
          (_) =>
              json(200, {'data': operation('succeeded', result: delivery())}),
        )
        ..on('GET', '/recommendations', (_) => json(200, {'data': delivery()}));
      await repo.request(scope);
      await repo.resume(scope);
      final row = (await db.select(db.recommendationRequests).get()).single;
      expect(row.phase, RecommendationRequestPhase.succeeded);
      expect(row.quotaUnits, 1);
      expect((await repo.watch(scope).first).isCurrent(now), isTrue);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
    },
  );

  test(
    'clears the old operation when the user explicitly starts a new request',
    () async {
      adapter
        ..on(
          'POST',
          '/recommendations/generate',
          (_) => json(202, {'data': operation('pending')}),
        )
        ..on(
          'GET',
          '/operations/$testOperation',
          (_) =>
              json(200, {'data': operation('succeeded', result: delivery())}),
        )
        ..on('GET', '/recommendations', (_) => json(200, {'data': delivery()}));
      await repo.request(scope);
      await repo.resume(scope);
      adapter.on(
        'POST',
        '/recommendations/generate',
        (_) => json(200, {'data': delivery(units: 0)}),
      );
      final first = (await db.select(db.recommendationRequests).get()).single;
      await repo.request(scope);
      final second = (await db.select(db.recommendationRequests).get()).single;
      expect(first.operationId, testOperation);
      expect(second.operationId, isNull);
      expect(second.requestKey, isNot(first.requestKey));
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(2));
      expect(second.quotaUnits, 0);
    },
  );

  test('records a controlled unavailable response as terminal '
      'without an automatic deferred charge', () async {
    adapter.on(
      'POST',
      '/recommendations/generate',
      (_) => json(503, {
        'type': 'about:blank',
        'status': 503,
        'title': 'AI unavailable',
        'code': 'ai_provider_unavailable',
      }),
    );
    await expectLater(repo.request(scope), throwsA(isA<ApiFailure>()));
    final row = (await db.select(db.recommendationRequests).get()).single;
    expect(row.phase, RecommendationRequestPhase.failed);
    expect(row.quotaUnits, 0);
    await repo.resume(scope);
    expect(adapter.requests, hasLength(1));
  });

  test(
    'keeps an operation result as a saved copy when freshness is unknown',
    () async {
      adapter
        ..on(
          'POST',
          '/recommendations/generate',
          (_) => json(202, {'data': operation('pending')}),
        )
        ..on(
          'GET',
          '/operations/$testOperation',
          (_) => json(200, {
            'data': operation('succeeded', result: delivery(until: null)),
          }),
        )
        ..on('GET', '/recommendations', (_) => json(200, {'data': null}));
      await repo.request(scope);
      await repo.resume(scope);
      final saved = await repo.watch(scope).first;
      expect(saved.answer!.effectiveUntil, isNull);
      expect(saved.isCurrent(now), isFalse);
      expect(saved.answer!.advice, isNotEmpty);
    },
  );

  test('does not repopulate private data after sign-out while '
      'a response is in flight', () async {
    final received = Completer<void>();
    final stream = StreamController<Uint8List>();
    adapter.on('GET', '/recommendations', (_) {
      received.complete();
      return ResponseBody(
        stream.stream,
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    });
    final refresh = repo.refresh(scope);
    await received.future;
    owner = null;
    await db.clearAll();
    stream.add(
      Uint8List.fromList(utf8.encode(jsonEncode({'data': delivery()}))),
    );
    await stream.close();
    await refresh;
    expect(await db.select(db.recommendationSnapshots).get(), isEmpty);
    expect(await db.select(db.recommendationRequests).get(), isEmpty);
  });

  test(
    'a malformed response cannot replace an earlier checked answer',
    () async {
      adapter.on(
        'GET',
        '/recommendations',
        (_) => json(200, {'data': delivery()}),
      );
      await repo.refresh(scope);
      final broken = delivery()..['regulations'] = 'invented';
      adapter.on('GET', '/recommendations', (_) => json(200, {'data': broken}));
      await expectLater(repo.refresh(scope), throwsA(isA<UnexpectedFailure>()));
      expect((await repo.watch(scope).first).answer!.regulations, 'unknown');
      expect((await repo.watch(scope).first).confirmedCurrent, isFalse);
    },
  );

  test('does not touch a closed database after a late response', () async {
    final received = Completer<void>();
    final stream = StreamController<Uint8List>();
    adapter.on('GET', '/recommendations', (_) {
      received.complete();
      return ResponseBody(
        stream.stream,
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    });
    final refresh = repo.refresh(scope);
    await received.future;
    repo.dispose();
    await db.close();
    databaseClosed = true;
    stream.add(
      Uint8List.fromList(utf8.encode(jsonEncode({'data': delivery()}))),
    );
    await stream.close();
    await refresh;
  });
}
