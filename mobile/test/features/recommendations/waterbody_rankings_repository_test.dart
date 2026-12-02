import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/recommendations/data/waterbody_rankings_repository.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/network/fake_adapter.dart';
import 'ranking_fixtures.dart';
import 'recommendation_fixtures.dart';

void main() {
  late AppDatabase db;
  late FakeAdapter adapter;
  late WaterbodyRankingsRepository repo;
  late ApiClient api;
  String? owner;
  final now = DateTime.utc(2026, 12, 2, 12);
  setUp(() async {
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
    api = ApiClient(
      Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
    repo = WaterbodyRankingsRepository(
      db,
      api,
      isOwner: (id) => owner == id,
      clock: () => now,
    );
  });
  tearDown(() async {
    repo.dispose();
    await db.close();
  });

  test(
    'free reads persist order offline and never write into daily snapshots',
    () async {
      adapter
        ..on(
          'GET',
          '/recommendations/ranking',
          (_) => json(200, {'data': rankingDelivery()}),
        )
        ..on('GET', '/recommendations', (_) => json(200, {'data': delivery()}));
      await repo.refresh(rankingScope());
      final daily = RecommendationsRepository(
        db,
        api,
        isOwner: (id) => owner == id,
        clock: () => now,
      );
      addTearDown(daily.dispose);
      const scope = RecommendationScope(
        userId: testOwner,
        waterbodyId: testWaterbody,
        date: '2026-12-02',
        timezone: 'UTC',
        language: 'en',
      );
      await daily.refresh(scope);
      expect(
        (await repo.watch(rankingScope()).first)
            .answer!
            .ranking
            .first
            .waterbodyId,
        otherWaterbody,
      );
      expect(
        (await daily.watch(scope).first).answer!.advice.single.confidence,
        .65,
      );
      expect(await db.select(db.recommendationSnapshots).get(), hasLength(2));
      expect(adapter.requests.every((r) => r.method == 'GET'), isTrue);
      adapter.on(
        'GET',
        '/recommendations/ranking',
        (_) => json(200, {'data': null}),
      );
      await repo.refresh(rankingScope());
      final saved = await repo.watch(rankingScope()).first;
      expect(saved.answer, isNotNull);
      expect(saved.isCurrent(now), isFalse);
    },
  );
  test(
    'one explicit comparison uses one operation and one quota receipt',
    () async {
      adapter
        ..on(
          'POST',
          '/recommendations/ranking/generate',
          (_) => json(202, {'data': rankingOperation('pending')}),
        )
        ..on(
          'GET',
          '/operations/$testOperation',
          (_) => json(200, {'data': rankingOperation('succeeded')}),
        )
        ..on(
          'GET',
          '/recommendations/ranking',
          (_) => json(200, {'data': rankingDelivery()}),
        );
      await repo.request(rankingScope());
      await repo.resume(rankingScope());
      final row = (await db.select(db.recommendationRequests).get()).single;
      expect(row.phase, RecommendationRequestPhase.succeeded);
      expect(row.quotaUnits, 1);
      expect(adapter.requests.where((r) => r.method == 'POST'), hasLength(1));
      expect(adapter.requests.first.data, rankingScope().query);
      expect((await repo.watch(rankingScope()).first).isCurrent(now), isTrue);
    },
  );
  test(
    'an unknown POST is retried only explicitly with the same durable key',
    () async {
      await expectLater(
        repo.request(rankingScope()),
        throwsA(isA<AppFailure>()),
      );
      final key = adapter.requests.single.headers['Idempotency-Key'];
      await repo.resume(rankingScope());
      expect(adapter.requests, hasLength(1));
      adapter.on(
        'POST',
        '/recommendations/ranking/generate',
        (_) => json(200, {'data': rankingDelivery(units: 0)}),
      );
      await repo.request(rankingScope());
      expect(adapter.requests.last.headers['Idempotency-Key'], key);
      expect(
        (await db.select(db.recommendationRequests).get()).single.quotaUnits,
        0,
      );
    },
  );
  test('invalid fractional quota receipt is a controlled failure', () async {
    final invalid = rankingDelivery();
    invalid['quota_units'] = 1.0;
    adapter.on(
      'POST',
      '/recommendations/ranking/generate',
      (_) => json(200, {'data': invalid}),
    );
    await expectLater(repo.request(rankingScope()), throwsA(isA<AppFailure>()));
    expect(await db.select(db.recommendationSnapshots).get(), isEmpty);
  });
  test('guest and foreign-owner requests cannot reach HTTP', () async {
    owner = null;
    await expectLater(repo.request(rankingScope()), throwsA(isA<AppFailure>()));
    owner = testOwner;
    await expectLater(
      repo.request(rankingScope(owner: otherWaterbody)),
      throwsA(isA<AppFailure>()),
    );
    expect(adapter.requests, isEmpty);
  });
  test(
    'candidate mismatch never overwrites a valid locally stored ranking',
    () async {
      adapter.on(
        'GET',
        '/recommendations/ranking',
        (_) => json(200, {'data': rankingDelivery()}),
      );
      await repo.refresh(rankingScope());
      final invalid = rankingDelivery();
      (invalid['ranking']! as List).removeLast();
      adapter.on(
        'GET',
        '/recommendations/ranking',
        (_) => json(200, {'data': invalid}),
      );
      await expectLater(
        repo.refresh(rankingScope()),
        throwsA(isA<AppFailure>()),
      );
      final saved = await repo.watch(rankingScope()).first;
      expect(saved.answer!.ranking, hasLength(2));
      expect(saved.isCurrent(now), isFalse);
    },
  );
}
