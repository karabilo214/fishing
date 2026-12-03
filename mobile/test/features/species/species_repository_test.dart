import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

import 'species_fixture.dart';

Map<String, Object?> speciesGolden() => jsonDecode(
  File('../backend/tests/Fixtures/species/canonical-json-v1.json')
      .readAsStringSync(),
) as Map<String, Object?>;

void main() {
  late AppDatabase db;
  late Dio dio;
  late SpeciesRepository repo;
  late List<Map<String, Object?>> rows;
  Map<String, Object?>? metaOverride;
  Map<String, Object?> Function(Map<String, Object?>)? tamper;
  Completer<void>? pageWait;
  Completer<void>? pageEntered;
  var failSecond = false;
  final requests = <RequestOptions>[];
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    dio = Dio();
    repo = SpeciesRepository(db, ApiClient(dio));
    rows = [
      speciesFixture(),
      speciesFixture(
        id: '00000000-0000-4000-8000-000000000002',
        scientific: 'Esox exemplaris',
        local: null,
      ),
    ];
    metaOverride = null;
    tamper = null;
    pageWait = null;
    pageEntered = null;
    failSecond = false;
    requests.clear();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          requests.add(request);
          final metadata = metaOverride ?? speciesMetadata(rows);
          if (request.path == '/species/catalog') {
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: request,
                data: {'data': metadata},
                statusCode: 200,
              ),
            );
            return;
          }
          final after = request.queryParameters['after'];
          if (after != null) {
            pageEntered?.complete();
            await pageWait?.future;
            if (failSecond) {
              handler.reject(
                DioException(
                  requestOptions: request,
                  type: DioExceptionType.connectionError,
                ),
              );
              return;
            }
          }
          final index = after == null
              ? 0
              : rows.indexWhere((value) => value['id'] == after) + 1;
          final page = {
            'data': [if (index < rows.length) rows[index]],
            'meta': {
              'version': metadata['version'],
              'content_sha256': metadata['content_sha256'],
              'count': metadata['count'],
              'next_after': index + 1 < rows.length ? rows[index]['id'] : null,
            },
          };
          handler.resolve(
            Response<Map<String, Object?>>(
              requestOptions: request,
              data: tamper?.call(page) ?? page,
              statusCode: 200,
            ),
          );
        },
      ),
    );
  });
  tearDown(() async {
    repo.dispose();
    dio.close(force: true);
    await db.close();
  });
  test('canonical Unicode golden is byte-identical to PHP including LF', () {
    final golden = speciesGolden();
    final entries = (golden['entries']! as List).cast<Map<String, Object?>>();
    final lines = entries
        .map((entry) => '${speciesCanonicalJson(entry)}\n')
        .join();
    expect(lines, golden['canonical_json_lines']);
    expect(sha256.convert(utf8.encode(lines)).toString(), golden['sha256']);
    final alias =
        ((entries.single['aliases']! as List).single as Map)['name']! as String;
    expect(alias.runes.toList().sublist(alias.runes.length - 4), [
      9,
      10,
      0x2028,
      0x2029,
    ]);
  });
  test('full verified snapshot activates and searches names locally', () async {
    expect((await repo.watchCatalog().first).active, isNull);
    expect(requests, isEmpty);
    await repo.download();
    expect((await repo.watchCatalog().first).active!.count, 2);
    final requestsAfter = requests.length;
    expect(
      (await repo.watchSearch('рыба').first).items.single.scientificName,
      'Perca exemplaris',
    );
    expect((await repo.watchSearch('EXEMPLARIS').first).items, hasLength(2));
    expect((await repo.watchSearch('%').first).items, isEmpty);
    expect(requests, hasLength(requestsAfter));
    expect(
      requests.every(
        (request) => !request.queryParameters.containsKey('query'),
      ),
      isTrue,
    );
  });
  test(
    'interrupted update retains active and explicit retry clears staging',
    () async {
      await repo.download();
      final old = (await repo.watchCatalog().first).active!.version;
      rows = [
        speciesFixture(scientific: 'Changed species'),
        speciesFixture(id: '00000000-0000-4000-8000-000000000002'),
      ];
      failSecond = true;
      await repo.download();
      expect((await repo.watchCatalog().first).active!.version, old);
      expect((await repo.watchSearch('Perca').first).items, isNotEmpty);
      expect(
        await (db.select(
          db.speciesCatalogSnapshots,
        )..where((row) => row.state.equals('staging'))).get(),
        hasLength(1),
      );
      failSecond = false;
      await repo.download();
      expect((await repo.watchCatalog().first).active!.version, isNot(old));
      expect(
        await (db.select(
          db.speciesCatalogSnapshots,
        )..where((row) => row.state.equals('staging'))).get(),
        isEmpty,
      );
    },
  );
  test('same version refresh cannot expose partial staged rows', () async {
    await repo.download();
    pageWait = Completer<void>();
    pageEntered = Completer<void>();
    final downloading = repo.download();
    await pageEntered!.future;
    expect((await repo.watchSearch('').first).items, hasLength(2));
    pageWait!.complete();
    await downloading;
    expect((await repo.watchSearch('').first).items, hasLength(2));
  });
  test('tampered digest never replaces active', () async {
    await repo.download();
    final before = (await repo.watchCatalog().first).active!.version;
    metaOverride = speciesMetadata(rows);
    rows.first['scientific_name'] = 'Tampered name';
    await repo.download();
    expect((await repo.watchCatalog().first).active!.version, before);
    expect((await repo.watchSearch('Tampered').first).items, isEmpty);
    expect((await repo.watchCatalog().first).phase, 'failed');
  });
  test(
    'mixed version and repeated order are rejected without active loss',
    () async {
      await repo.download();
      final before = (await repo.watchCatalog().first).active!.version;
      tamper = (page) {
        (page['meta']! as Map<String, Object?>)['version'] = '0' * 64;
        return page;
      };
      await repo.download();
      expect((await repo.watchCatalog().first).active!.version, before);
      tamper = null;
      rows = rows.reversed.toList();
      await repo.download();
      expect((await repo.watchCatalog().first).active!.version, before);
    },
  );
  test(
    'public catalog survives clearAll while private rows are erased',
    () async {
      await repo.download();
      await db
          .into(db.syncState)
          .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
      await db.clearAll();
      expect(await db.select(db.syncState).get(), isEmpty);
      expect((await repo.watchSearch('').first).items, hasLength(2));
      expect((await repo.watchCatalog().first).active, isNotNull);
    },
  );
  test('source URLs and forbidden biological fields fail closed', () {
    expect(
      () => speciesSourceUrl('https://evil.example/x'),
      throwsFormatException,
    );
    expect(
      () => speciesSourceUrl('http://api.checklistbank.org/x'),
      throwsFormatException,
    );
    expect(
      () => speciesSourceUrl('https://user@api.checklistbank.org/x'),
      throwsFormatException,
    );
    final value = speciesFixture()..['weight_kg'] = 100;
    expect(() => SpeciesTaxon(value), throwsFormatException);
  });
  test(
    'interrupted persisted download does not disable explicit recovery',
    () async {
      await db
          .into(db.speciesCatalogState)
          .insert(
            SpeciesCatalogStateCompanion.insert(
              key: 'download',
              value: jsonEncode({'phase': 'downloading', 'received': 1}),
            ),
          );
      expect((await repo.watchCatalog().first).phase, 'failed');
      await repo.download();
      expect((await repo.watchCatalog().first).active, isNotNull);
    },
  );
}
