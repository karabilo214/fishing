import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/species/domain/angling_species.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

final speciesRepositoryProvider = Provider<SpeciesRepository>((ref) {
  final repo = SpeciesRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});
final speciesCatalogProvider = StreamProvider<SpeciesCatalogStatus>(
  (ref) => ref.watch(speciesRepositoryProvider).watchCatalog(),
);
typedef SpeciesSearch = ({
  String query,
  int limit,
  AnglingWater water,
  String languageCode,
});
// Explicit family arguments describe its public type.
// ignore: specify_nonobvious_property_types
final speciesSearchProvider = StreamProvider.autoDispose
    .family<SpeciesSearchPage, SpeciesSearch>(
      (ref, selection) => ref
          .watch(speciesRepositoryProvider)
          .watchSearch(
            selection.query,
            limit: selection.limit,
            water: selection.water,
            languageCode: selection.languageCode,
          ),
    );
// Explicit family arguments describe the public provider type.
// ignore: specify_nonobvious_property_types
final speciesDetailsProvider = StreamProvider.autoDispose
    .family<SpeciesCatalogEntry?, String>(
      (ref, id) => ref.watch(speciesRepositoryProvider).watchDetails(id),
    );

class SpeciesCatalogEntry {
  const new(this.taxon, this.metadata, this.downloadedAt);
  final SpeciesTaxon taxon;
  final SpeciesCatalogMetadata metadata;
  final DateTime downloadedAt;
}

class SpeciesSearchPage {
  const new(this.items, {required this.hasMore, this.catalogVersion});
  final String? catalogVersion;
  final List<SpeciesTaxon> items;
  final bool hasMore;
}

class _DigestResult implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

class SpeciesRepository {
  new(this.db, this.api);
  final AppDatabase db;
  final ApiClient api;
  bool _busy = false;
  bool _closed = false;
  CancelToken? _cancel;
  void dispose() {
    _closed = true;
    _cancel?.cancel();
  }

  Future<void> _state(Map<String, Object?> value) => db
      .into(db.speciesCatalogState)
      .insertOnConflictUpdate(
        SpeciesCatalogStateCompanion.insert(
          key: 'download',
          value: jsonEncode(value),
        ),
      )
      .then((_) {});
  Stream<SpeciesCatalogStatus> watchCatalog() =>
      db.select(db.speciesCatalogState).watch().asyncMap((rows) async {
        final values = {for (final row in rows) row.key: row.value};
        final progress = values['download'] == null
            ? <String, Object?>{}
            : jsonDecode(values['download']!) as Map<String, Object?>;
        final pointer = values['active_snapshot'];
        final active = pointer == null
            ? null
            : await (db.select(
                db.speciesCatalogSnapshots,
              )..where((row) => row.id.equals(pointer))).getSingleOrNull();
        return SpeciesCatalogStatus(
          active: active == null
              ? null
              : SpeciesCatalogMetadata(
                  speciesObject(jsonDecode(active.metadata)),
                ),
          downloadedAt: active?.createdAt,
          phase: progress['phase'] == 'downloading' && !_busy
              ? 'failed'
              : progress['phase'] as String? ?? 'idle',
          received: progress['received'] as int? ?? 0,
          errorCode: progress['error'] as String?,
        );
      });
  Stream<SpeciesSearchPage> watchSearch(
    String query, {
    int limit = 100,
    AnglingWater? water,
    String? languageCode,
  }) {
    if (limit < 1) throw ArgumentError.value(limit, 'limit');
    final term = query.trim().toLowerCase();
    final names = water == null ? const <String>[] : anglingSpecies(water);
    final displayedMatches = languageCode == null || term.isEmpty
        ? const <String>[]
        : names.where((name) {
            final label = anglingDisplayName(name, languageCode)?.toLowerCase();
            return label != null &&
                label.replaceAll('ё', 'е').contains(term.replaceAll('ё', 'е'));
          }).toList();
    String nameFilter(Iterable<String> values) =>
        r"json_extract(t.payload, '$.scientific_name') IN "
        "(${List.filled(values.length, '?').join(', ')})";
    final anglingFilter = water == null ? '' : 'AND ${nameFilter(names)}';
    final displayNameFilter = displayedMatches.isEmpty
        ? ''
        : 'OR ${nameFilter(displayedMatches)}';
    return db
        .customSelect(
          '''
SELECT t.*,c.version AS catalog_version FROM species_taxa t
      INNER JOIN species_catalog_state s ON s.key = 'active_snapshot' AND s.value = t.snapshot_id
      INNER JOIN species_catalog_snapshots c ON c.id=t.snapshot_id
      WHERE (instr(t.search_text, ?) > 0 $displayNameFilter) $anglingFilter
      ORDER BY t.search_text,t.id LIMIT ?''',
          variables: [
            Variable.withString(term),
            for (final name in displayedMatches) Variable.withString(name),
            for (final name in names) Variable.withString(name),
            Variable.withInt(limit + 1),
          ],
          readsFrom: {
            db.speciesTaxa,
            db.speciesCatalogState,
            db.speciesCatalogSnapshots,
          },
        )
        .watch()
        .map(
          (rows) => SpeciesSearchPage(
            [
              for (final row in rows.take(limit))
                SpeciesTaxon(
                  speciesObject(jsonDecode(row.read<String>('payload'))),
                ),
            ],
            hasMore: rows.length > limit,
            catalogVersion: rows.firstOrNull?.read<String>('catalog_version'),
          ),
        );
  }

  Stream<SpeciesCatalogEntry?> watchDetails(String id) => db
      .customSelect(
        'SELECT t.payload,c.metadata,c.created_at FROM species_taxa t '
        "INNER JOIN species_catalog_state s ON s.key='active_snapshot' "
        'AND s.value=t.snapshot_id INNER JOIN species_catalog_snapshots c '
        'ON c.id=t.snapshot_id WHERE t.id=?',
        variables: [Variable.withString(id)],
        readsFrom: {
          db.speciesTaxa,
          db.speciesCatalogState,
          db.speciesCatalogSnapshots,
        },
      )
      .watchSingleOrNull()
      .map(
        (row) => row == null
            ? null
            : SpeciesCatalogEntry(
                SpeciesTaxon(
                  speciesObject(jsonDecode(row.read<String>('payload'))),
                ),
                SpeciesCatalogMetadata(
                  speciesObject(jsonDecode(row.read<String>('metadata'))),
                ),
                row.read<DateTime>('created_at'),
              ),
      );
  Future<SpeciesTaxon?> read(String id) async {
    final result = await db
        .customSelect(
          '''
SELECT t.payload FROM species_taxa t
      INNER JOIN species_catalog_state s ON s.key='active_snapshot' AND s.value=t.snapshot_id WHERE t.id=?''',
          variables: [Variable.withString(id)],
          readsFrom: {db.speciesTaxa, db.speciesCatalogState},
        )
        .getSingleOrNull();
    return result == null
        ? null
        : SpeciesTaxon(
            speciesObject(jsonDecode(result.read<String>('payload'))),
          );
  }

  Future<Map<String, Object?>> _get(
    String path,
    CancelToken token, {
    Map<String, Object?>? query,
  }) async {
    final response = await api.dio.get<Map<String, Object?>>(
      path,
      queryParameters: query,
      options: Options(followRedirects: false),
      cancelToken: token,
    );
    if (_closed || response.data == null) {
      throw const FormatException('Species download interrupted.');
    }
    return response.data!;
  }

  Future<Map<String, Object?>> _metadata(CancelToken token) async {
    try {
      return await _get(
        '/species/catalog',
        token,
        query: {'schema_version': 'v2'},
      );
    } on DioException catch (error) {
      // Fallback is only for an absent/unsupported V2 release, never network or invalid data.
      if (!const [404, 422, 503].contains(error.response?.statusCode)) rethrow;
      return await _get('/species/catalog', token);
    }
  }

  Future<void> _cleanupInactive() async {
    final pointer = await (db.select(
      db.speciesCatalogState,
    )..where((row) => row.key.equals('active_snapshot'))).getSingleOrNull();
    final snapshots =
        await (db.select(db.speciesCatalogSnapshots)..where(
              (row) => pointer == null
                  ? const Constant(true)
                  : row.id.isNotValue(pointer.value),
            ))
            .get();
    for (final snapshot in snapshots) {
      while (!_closed) {
        final ids =
            await (db.selectOnly(db.speciesTaxa)
                  ..addColumns([db.speciesTaxa.id])
                  ..where(db.speciesTaxa.snapshotId.equals(snapshot.id))
                  ..limit(500))
                .map((row) => row.read(db.speciesTaxa.id)!)
                .get();
        if (ids.isEmpty) break;
        final removed = await db.transaction(() async {
          final current =
              await (db.select(db.speciesCatalogState)
                    ..where((row) => row.key.equals('active_snapshot')))
                  .getSingleOrNull();
          if (current?.value == snapshot.id || _closed) return 0;
          return await (db.delete(db.speciesTaxa)..where(
                (row) => row.snapshotId.equals(snapshot.id) & row.id.isIn(ids),
              ))
              .go();
        });
        if (removed == 0) break;
      }
      if (_closed) return;
      await db.transaction(() async {
        final current = await (db.select(
          db.speciesCatalogState,
        )..where((row) => row.key.equals('active_snapshot'))).getSingleOrNull();
        if (current?.value == snapshot.id) return;
        final remaining =
            await (db.selectOnly(db.speciesTaxa)
                  ..addColumns([db.speciesTaxa.id.count()])
                  ..where(db.speciesTaxa.snapshotId.equals(snapshot.id)))
                .map((row) => row.read(db.speciesTaxa.id.count()))
                .getSingle();
        if (remaining == 0) {
          await (db.delete(
            db.speciesCatalogSnapshots,
          )..where((row) => row.id.equals(snapshot.id))).go();
        }
      });
    }
  }

  Future<void> download() async {
    if (_busy || _closed) return;
    _busy = true;
    final token = CancelToken();
    _cancel = token;
    var received = 0;
    var receivedBytes = 0;
    try {
      await _state({'phase': 'downloading', 'received': 0});
      await _cleanupInactive();
      final metadata = SpeciesCatalogMetadata(
        speciesObject((await _metadata(token))['data']),
      );
      final snapshot = const Uuid().v4();
      await db
          .into(db.speciesCatalogSnapshots)
          .insert(
            SpeciesCatalogSnapshotsCompanion.insert(
              id: snapshot,
              version: metadata.version,
              metadata: jsonEncode(metadata.data),
              state: 'staging',
              createdAt: DateTime.now().toUtc(),
            ),
          );
      final result = _DigestResult();
      final digest = sha256.startChunkedConversion(result);
      String? cursor;
      String? lastId;
      do {
        final page = await _get(
          '/species',
          token,
          query: {
            'version': metadata.version,
            'after': ?cursor,
            if (metadata.isV2) 'schema_version': 'v2',
          },
        );
        final meta = speciesObject(page['meta']);
        if (meta['version'] != metadata.version ||
            meta['content_sha256'] != metadata.version ||
            meta['count'] != metadata.count ||
            !meta.containsKey('next_after') ||
            page['data'] is! List<Object?>) {
          throw const FormatException('Species page does not match snapshot.');
        }
        final values = page['data']! as List<Object?>;
        if (values.length > 500) {
          throw const FormatException('Species page is oversized.');
        }
        final taxa = <SpeciesTaxon>[];
        final payloads = <String>[];
        final sources = {
          for (final source in metadata.data['sources']! as List<Object?>)
            speciesObject(source)['id'],
        };
        for (final value in values) {
          final taxon = SpeciesTaxon(speciesObject(value));
          if (taxon.data.containsKey('editorial') != metadata.isV2) {
            throw const FormatException('Species schema mismatch.');
          }
          if (lastId != null && taxon.id.compareTo(lastId) <= 0) {
            throw const FormatException('Species order is invalid.');
          }
          for (final source in taxon.data['source_records']! as List<Object?>) {
            if (!sources.contains(speciesObject(source)['source_id'])) {
              throw const FormatException('Unknown catalog source.');
            }
          }
          final payload = speciesCanonicalJson(taxon.data);
          final bytes = utf8.encode('$payload\n');
          digest.add(bytes);
          receivedBytes += bytes.length;
          payloads.add(payload);
          taxa.add(taxon);
          lastId = taxon.id;
          received++;
        }
        final next = meta['next_after'];
        if (received > metadata.count ||
            next != null &&
                (next is! String ||
                    next != lastId ||
                    values.isEmpty ||
                    received >= metadata.count)) {
          throw const FormatException('Species cursor is invalid.');
        }
        if (_closed) return;
        await db.transaction(() async {
          await db.batch((batch) {
            for (var index = 0; index < taxa.length; index++) {
              final taxon = taxa[index];
              batch.insert(
                db.speciesTaxa,
                SpeciesTaxaCompanion.insert(
                  snapshotId: snapshot,
                  id: taxon.id,
                  payload: payloads[index],
                  searchText: taxon.searchText,
                ),
              );
            }
          });
          await _state({'phase': 'downloading', 'received': received});
        });
        cursor = next as String?;
      } while (cursor != null);
      digest.close();
      if (received != metadata.count ||
          receivedBytes != metadata.data['canonical_bytes'] ||
          result.value.toString() != metadata.version) {
        throw const FormatException('Species digest is invalid.');
      }
      if (_closed) return;
      await db.transaction(() async {
        final count =
            await (db.selectOnly(db.speciesTaxa)
                  ..addColumns([db.speciesTaxa.id.count()])
                  ..where(db.speciesTaxa.snapshotId.equals(snapshot)))
                .map((row) => row.read(db.speciesTaxa.id.count()))
                .getSingle();
        if (count != metadata.count || _closed) {
          throw const FormatException('Incomplete species snapshot.');
        }
        await (db.update(
          db.speciesCatalogSnapshots,
        )..where((row) => row.id.equals(snapshot))).write(
          const SpeciesCatalogSnapshotsCompanion(state: Value('active')),
        );
        await db
            .into(db.speciesCatalogState)
            .insertOnConflictUpdate(
              SpeciesCatalogStateCompanion.insert(
                key: 'active_snapshot',
                value: snapshot,
              ),
            );
        await _state({'phase': 'idle', 'received': received});
      });
    } on Object catch (error) {
      if (!_closed) {
        await _state({
          'phase': 'failed',
          'received': received,
          'error': error is FormatException
              ? 'catalog_invalid'
              : 'catalog_download_failed',
        });
      }
    } finally {
      _busy = false;
      if (identical(_cancel, token)) _cancel = null;
    }
  }
}
