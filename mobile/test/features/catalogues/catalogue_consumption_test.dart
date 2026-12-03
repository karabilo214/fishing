import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/tackle/data/tackle_category_repository.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:flutter_test/flutter_test.dart';

import '../species/species_fixture.dart';

Map<String, Object?> curatedSpeciesFixture() => {
  ...speciesFixture(),
  'aliases': <Object?>[
    ...speciesFixture()['aliases']! as List,
    {
      'language': 'de',
      'name': 'Inherited alias',
      'source_ids': ['col:317005:TEST1'],
    },
  ],
  'editorial': {
    'names': {
      'en': ['Curated fish Δ'],
      'de': null,
      'ru': <String>[],
      'uk': null,
    },
    'notes': {
      'en': 'Editorial explanation',
      'de': null,
      'ru': null,
      'uk': null,
    },
    'provenance': {
      'kind': 'fishtactix_editorial',
      'revision': '00000000-0000-4000-8000-000000000099',
      'published_at': '2026-12-03T00:00:00Z',
    },
  },
};
Map<String, Object?> curatedMetadata(List<Map<String, Object?>> rows) => {
  ...speciesMetadata(rows),
  'schema_version': 'species-catalog/v2',
  'source_version': 'a' * 64,
};
Map<String, Object?> categoryFixture() => {
  'schema_version': 'tackle-catalog/v2',
  'version': 'b' * 64,
  'published_at': '2026-12-03T00:00:00Z',
  'categories': [
    for (final (index, category) in TackleCategory.values.indexed)
      {
        'id': category.name,
        'labels': {
          'en': 'Published ${category.name}',
          'de': 'DE ${category.name}',
          'ru': 'RU ${category.name}',
          'uk': 'UK ${category.name}',
        },
        'position': 6 - index,
      },
  ],
  'fields': <Object?>[],
};
void main() {
  test('V2 binds digest and preserves both naming layers offline', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final dio = Dio();
    final repo = SpeciesRepository(db, ApiClient(dio));
    addTearDown(() async {
      repo.dispose();
      await db.close();
      dio.close();
    });
    final rows = [curatedSpeciesFixture()];
    final metadata = curatedMetadata(rows);
    var online = true;
    final requests = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request);
          if (!online) {
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.connectionError,
              ),
            );
            return;
          }
          handler.resolve(
            Response<Map<String, Object?>>(
              requestOptions: request,
              statusCode: 200,
              data: request.path == '/species/catalog'
                  ? {'data': metadata}
                  : {
                      'data': rows,
                      'meta': {
                        'version': metadata['version'],
                        'content_sha256': metadata['version'],
                        'count': 1,
                        'next_after': null,
                      },
                    },
            ),
          );
        },
      ),
    );
    await repo.download();
    expect((await repo.watchCatalog().first).active?.isV2, isTrue);
    expect(
      requests.every((r) => r.queryParameters['schema_version'] == 'v2'),
      isTrue,
    );
    online = false;
    final taxon = (await repo.watchSearch('Curated fish').first).items.single;
    expect(taxon.names('en'), ['Curated fish Δ']);
    expect(taxon.names('ru'), isEmpty);
    expect(taxon.names('de'), isNotEmpty);
    expect(taxon.note('en'), 'Editorial explanation');
    expect((await repo.watchSearch('Рыба-пример').first).items, isNotEmpty);
    final count = requests.length;
    await db.clearAll();
    expect((await repo.watchDetails(taxon.id).first)?.taxon.names('en'), [
      'Curated fish Δ',
    ]);
    expect(requests.length, count);
    final oldVersion = (await repo.watchCatalog().first).active!.version;
    await repo.download();
    expect((await repo.watchCatalog().first).active!.version, oldVersion);
  });
  for (final status in [404, 422, 503]) {
    test(
      'unsupported/missing V2 $status falls back to V1 and pages stay V1',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        final dio = Dio();
        final repo = SpeciesRepository(db, ApiClient(dio));
        addTearDown(() async {
          repo.dispose();
          await db.close();
          dio.close();
        });
        final rows = [speciesFixture()];
        final metadata = speciesMetadata(rows);
        final requests = <RequestOptions>[];
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add(request);
              if (request.path == '/species/catalog' &&
                  request.queryParameters['schema_version'] == 'v2') {
                handler.reject(
                  DioException(
                    requestOptions: request,
                    response: Response<Object?>(
                      requestOptions: request,
                      statusCode: status,
                    ),
                    type: DioExceptionType.badResponse,
                  ),
                );
                return;
              }
              handler.resolve(
                Response<Map<String, Object?>>(
                  requestOptions: request,
                  statusCode: 200,
                  data: request.path == '/species/catalog'
                      ? {'data': metadata}
                      : {
                          'data': rows,
                          'meta': {
                            'version': metadata['version'],
                            'content_sha256': metadata['version'],
                            'count': 1,
                            'next_after': null,
                          },
                        },
                ),
              );
            },
          ),
        );
        await repo.download();
        expect((await repo.watchCatalog().first).active?.isV2, isFalse);
        expect(
          requests.last.queryParameters.containsKey('schema_version'),
          isFalse,
        );
      },
    );
  }
  test('invalid V2 and transport failures never silently request V1', () async {
    for (final bad in ['invalid', 'offline']) {
      final db = AppDatabase(NativeDatabase.memory());
      final dio = Dio();
      final repo = SpeciesRepository(db, ApiClient(dio));
      var calls = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            calls++;
            if (bad == 'offline') {
              handler.reject(
                DioException(
                  requestOptions: request,
                  type: DioExceptionType.connectionError,
                ),
              );
            } else {
              handler.resolve(
                Response<Map<String, Object?>>(
                  requestOptions: request,
                  statusCode: 200,
                  data: {
                    'data': {'schema_version': 'broken'},
                  },
                ),
              );
            }
          },
        ),
      );
      await repo.download();
      expect(calls, 1);
      expect((await repo.watchCatalog().first).active, isNull);
      repo.dispose();
      await db.close();
      dio.close();
    }
  });
  test(
    'public category cache is atomic and survives failures and logout',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final dio = Dio();
      final repo = TackleCategoryRepository(db, () => ApiClient(dio));
      addTearDown(() async {
        repo.dispose();
        await db.close();
        dio.close();
      });
      var payload = categoryFixture();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) => handler.resolve(
            Response<Map<String, Object?>>(
              requestOptions: request,
              statusCode: 200,
              data: {'data': payload},
            ),
          ),
        ),
      );
      await repo.refresh();
      final saved = (await repo.watch().first)!;
      expect(saved.ordered.first, TackleCategory.other);
      expect(saved.label(TackleCategory.rods, 'en'), 'Published rods');
      await db.clearAll();
      expect((await repo.watch().first)?.version, saved.version);
      payload =
          jsonDecode(jsonEncode(categoryFixture())) as Map<String, Object?>;
      ((payload['categories']! as List<Object?>).first!
              as Map<String, Object?>)['id'] =
          'unknown';
      await repo.refresh();
      expect((await repo.watch().first)?.version, saved.version);
      payload = {...categoryFixture(), 'version': null, 'published_at': null};
      await repo.refresh();
      expect((await repo.watch().first)?.version, saved.version);
    },
  );
  test('editorial parser rejects missing languages and forged provenance', () {
    final bad = curatedSpeciesFixture();
    (bad['editorial']! as Map)['provenance'] = {'kind': 'fishbase'};
    expect(() => SpeciesTaxon(bad), throwsFormatException);
    final missing = curatedSpeciesFixture();
    ((missing['editorial']! as Map)['names'] as Map).remove('de');
    expect(() => SpeciesTaxon(missing), throwsFormatException);
  });
}
