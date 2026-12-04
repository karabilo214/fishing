import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/relief/data/relief_repository.dart';
import 'package:fishtactix/features/relief/domain/relief_pages.dart';
import 'package:fishtactix/features/relief/domain/relief_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/network/fake_adapter.dart';
import 'relief_fixtures.dart';
import 'relief_survey_fixtures.dart';

void main() {
  late AppDatabase db;
  late FakeAdapter adapter;
  late ReliefRepository repo;
  final scopes = [survey('S1'), survey('S2')];
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    adapter = FakeAdapter();
    repo = ReliefRepository(
      db,
      ApiClient(
        Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
          ..httpClientAdapter = adapter,
      ),
    );
    adapter
      ..on('GET', rootPath, (_) => json(200, {'data': root(scopes)}))
      ..on('GET', '$rootPath/pages', (request) {
        final scope = scopes.singleWhere(
          (s) => s['key'] == request.queryParameters['scope'],
        );
        final snapshot = part(scope);
        final all =
            ((snapshot['artifact']!
                        as Map<String, Object?>)['feature_collection']!
                    as Map<String, Object?>)['features']!
                as List<Object?>;
        final offset = request.queryParameters['offset']! as int;
        return json(200, {
          'data': reliefPage(
            snapshot,
            offset: offset,
            nextOffset: offset == 0 ? 1 : null,
            total: 2,
            features: [all[offset]],
          ),
        });
      });
  });
  tearDown(() => db.close());

  test('loads all surveys and reads the saved set offline', () async {
    await repo.refresh(body, dataset);
    expect(adapter.requests, hasLength(5));
    final saved = await repo.watchSurveys(body, dataset).first;
    expect(saved, hasLength(2));
    for (final scope in scopes) {
      final value = await repo
          .watch(body, dataset, scopeKey: scope['key']! as String)
          .first;
      expect(
        value!.artifact!['feature_collection'],
        (part(scope)['artifact']!
            as Map<String, Object?>)['feature_collection'],
      );
    }
    final count = adapter.requests.length;
    final reopened = ReliefRepository(db, repo.api);
    expect(await reopened.watchSurveys(body, dataset).first, hasLength(2));
    expect(adapter.requests, hasLength(count));
  });

  test('keeps the old set when a later page fails', () async {
    await repo.refresh(body, dataset);
    final before = await db.select(db.reliefSnapshotCaches).get();
    final reply = Completer<void>();
    adapter.on('GET', '$rootPath/pages', (request) {
      if (request.queryParameters['offset'] == 1) {
        return delayedRelief(reply, {'error': 'unavailable'}, status: 503);
      }
      final snapshot = part(scopes.first);
      final all =
          ((snapshot['artifact']!
                      as Map<String, Object?>)['feature_collection']!
                  as Map<String, Object?>)['features']!
              as List<Object?>;
      return json(200, {
        'data': reliefPage(
          snapshot,
          nextOffset: 1,
          total: 2,
          features: [all.first],
        ),
      });
    });
    final pending = repo.refresh(body, dataset);
    final expectation = expectLater(pending, throwsA(isA<AppFailure>()));
    while (!adapter.requests.any(
      (r) =>
          r.queryParameters['offset'] == 1 && adapter.requests.indexOf(r) >= 5,
    )) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(await db.select(db.reliefSnapshotCaches).get(), before);
    reply.complete();
    await expectation;
    expect(await db.select(db.reliefSnapshotCaches).get(), before);
  });

  test('rejects mixed revisions without changing the saved set', () async {
    await repo.refresh(body, dataset);
    final before = await db.select(db.reliefSnapshotCaches).get();
    adapter.on('GET', '$rootPath/pages', (request) {
      final snapshot = part(scopes.first);
      if (request.queryParameters['offset'] == 1) {
        return json(200, {
          'data': {
            ...reliefPage(snapshot, offset: 1, features: []),
            'status': 'revision_changed',
            'revision': 'f' * 64,
          },
        });
      }
      final all =
          ((snapshot['artifact']!
                      as Map<String, Object?>)['feature_collection']!
                  as Map<String, Object?>)['features']!
              as List<Object?>;
      return json(200, {
        'data': reliefPage(
          snapshot,
          nextOffset: 1,
          total: 2,
          features: [all.first],
        ),
      });
    });
    await expectLater(repo.refresh(body, dataset), throwsFormatException);
    expect(await db.select(db.reliefSnapshotCaches).get(), before);
  });

  test('bounds the whole multi-survey download before committing', () async {
    await repo.refresh(body, dataset);
    final before = await db.select(db.reliefSnapshotCaches).get();
    adapter.requests.clear();
    adapter.on('GET', '$rootPath/pages', (request) {
      final scope = scopes.singleWhere(
        (s) => s['key'] == request.queryParameters['scope'],
      );
      final snapshot = part(scope);
      final collection =
          (snapshot['artifact']! as Map<String, Object?>)['feature_collection']!
              as Map<String, Object?>;
      final template =
          (collection['features']! as List<Object?>).first!
              as Map<String, Object?>;
      final offset = request.queryParameters['offset']! as int;
      final feature = {
        ...template,
        'id': sha256.convert(utf8.encode('${scope['key']}:$offset')).toString(),
      };
      return json(200, {
        'data': reliefPage(
          snapshot,
          offset: offset,
          nextOffset: offset == 128 ? null : offset + 1,
          total: 129,
          features: [feature],
        ),
      });
    });
    await expectLater(repo.refresh(body, dataset), throwsFormatException);
    expect(adapter.requests.length, lessThanOrEqualTo(258));
    expect(await db.select(db.reliefSnapshotCaches).get(), before);
  });

  test('rejects a dataset replacement between surveys', () async {
    await repo.refresh(body, dataset);
    final before = await db.select(db.reliefSnapshotCaches).get();
    adapter.on('GET', '$rootPath/pages', (request) {
      final scope = scopes.singleWhere(
        (s) => s['key'] == request.queryParameters['scope'],
      );
      final snapshot = part(scope);
      if (scope == scopes.last) {
        final artifact = snapshot['artifact']! as Map<String, Object?>;
        artifact['source_sha256'] = 'f' * 64;
        final features =
            (artifact['feature_collection']!
                    as Map<String, Object?>)['features']!
                as List<Object?>;
        for (final feature in features) {
          final properties =
              (feature! as Map<String, Object?>)['properties']!
                  as Map<String, Object?>;
          (properties['provenance']! as Map<String, Object?>)['source_sha256'] =
              'f' * 64;
        }
      }
      return json(200, {'data': reliefPage(snapshot)});
    });
    await expectLater(repo.refresh(body, dataset), throwsFormatException);
    expect(await db.select(db.reliefSnapshotCaches).get(), before);
  });

  test(
    'clears all saved survey geometry after confirmed provider revocation',
    () async {
      await repo.refresh(body, dataset);
      adapter.on(
        'GET',
        '$rootPath/pages',
        (_) => json(200, {
          'data': reliefPage({
            ...part(scopes.first),
            'status': 'provider_disabled',
            'artifact': null,
          }),
        }),
      );
      await repo.refresh(body, dataset);
      expect(await repo.watchSurveys(body, dataset).first, isEmpty);
      expect(
        (await repo.watch(body, dataset).first)!.status,
        'provider_disabled',
      );
    },
  );

  test(
    'a late page cannot restore a survey after source coverage is removed',
    () async {
      await repo.refresh(body, dataset);
      final reply = Completer<void>();
      adapter.on(
        'GET',
        '$rootPath/pages',
        (_) => delayedRelief(reply, {'data': reliefPage(part(scopes.first))}),
      );
      final pending = repo.refresh(body, dataset);
      while (adapter.requests.length < 7) {
        await Future<void>.delayed(Duration.zero);
      }
      await repo.refreshMeasuredSources(
        body,
        reliefDepthContext(body, [], mode: 'C'),
      );
      reply.complete();
      await pending;
      expect(await db.select(db.reliefSnapshotCaches).get(), isEmpty);
    },
  );

  test('rejects incomplete foreign or inconsistent page sequences', () {
    final snapshot = part(scopes.first);
    final all =
        ((snapshot['artifact']! as Map<String, Object?>)['feature_collection']!
                as Map<String, Object?>)['features']!
            as List<Object?>;
    for (final field in [
      'offset',
      'total_features',
      'scope_key',
      'next_offset',
    ]) {
      final pages = ReliefPages(body, dataset, scopes.first['key']! as String);
      final first = reliefPage(
        snapshot,
        nextOffset: 1,
        total: 2,
        features: [all.first],
      );
      expect(pages.add(first), isNull);
      final second = reliefPage(
        snapshot,
        offset: 1,
        total: 2,
        features: [all.last],
      );
      second[field] = switch (field) {
        'offset' => 0,
        'total_features' => 3,
        'scope_key' => 'f' * 64,
        _ => 1,
      };
      expect(() => pages.add(second), throwsFormatException);
    }
    final pages = ReliefPages(body, dataset, scopes.first['key']! as String);
    final duplicate = reliefPage(
      snapshot,
      total: 2,
      features: [all.first, all.first],
    );
    final envelope = pages.add(duplicate)!;
    expect(
      () => ReliefSnapshot.fromJson(
        envelope,
        waterbodyId: body,
        datasetId: dataset,
        checkedAt: DateTime.now(),
        scopeKey: scopes.first['key']! as String,
      ),
      throwsFormatException,
    );
  });
}
