import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/relief/domain/relief_pages.dart';
import 'package:fishtactix/features/relief/domain/relief_snapshot.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

class ReliefRepository {
  new(this.db, this.api, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final AppDatabase db;
  final ApiClient api;
  final DateTime Function() clock;
  static const savedLimit = 50;
  static const int savedBytes = 128 * 1024 * 1024;
  final _running =
      <(String, String), ({int generation, Future<void> future})>{};
  final _generations = <String, int>{};
  final _sources = <String, Set<String>>{};

  Stream<ReliefSnapshot?> watch(
    String waterbodyId,
    String dataset, {
    String scopeKey = 'waterbody',
  }) {
    final waterbody = waterbodyId.toLowerCase();
    return (db.select(db.reliefSnapshotCaches)..where(
          (r) =>
              r.waterbodyId.equals(waterbody) &
              r.datasetId.equals(dataset) &
              r.scopeKey.equals(scopeKey),
        ))
        .watchSingleOrNull()
        .map((row) {
          if (row == null) return null;
          if (_digest(row.payload) != row.payloadSha256) {
            throw const FormatException('Stored relief integrity check failed');
          }
          return ReliefSnapshot.fromJson(
            jsonDecode(row.payload) as Map<String, Object?>,
            waterbodyId: waterbody,
            datasetId: dataset,
            checkedAt: row.checkedAt,
            scopeKey: scopeKey,
          );
        });
  }

  Stream<List<ReliefSnapshot>> watchSurveys(
    String waterbodyId,
    String dataset,
  ) => watchGroup(
    waterbodyId,
    dataset,
  ).map((rows) => rows.where((r) => r.scopeKey != 'waterbody').toList());

  /// Reads the root and surveys at one SQLite transaction boundary.
  Stream<List<ReliefSnapshot>> watchGroup(String waterbodyId, String dataset) {
    final body = waterbodyId.toLowerCase();
    return (db.select(db.reliefSnapshotCaches)
          ..where(
            (r) => r.waterbodyId.equals(body) & r.datasetId.equals(dataset),
          )
          ..orderBy([(r) => OrderingTerm.asc(r.scopeKey)]))
        .watch()
        .map(
          (rows) => [
            for (final row in rows)
              ReliefSnapshot.fromJson(
                _checkedPayload(row),
                waterbodyId: body,
                datasetId: dataset,
                checkedAt: row.checkedAt,
                scopeKey: row.scopeKey,
              ),
          ],
        );
  }

  Map<String, Object?> _checkedPayload(ReliefSnapshotCache row) {
    if (_digest(row.payload) != row.payloadSha256) {
      throw const FormatException('Stored relief integrity check failed');
    }
    return jsonDecode(row.payload) as Map<String, Object?>;
  }

  bool _current(String body, String dataset, int generation) =>
      (_generations[body] ?? 0) == generation &&
      (!_sources.containsKey(body) || _sources[body]!.contains(dataset));

  Future<void> refresh(String waterbodyId, String dataset) {
    final body = waterbodyId.toLowerCase();
    final generation = _generations[body] ?? 0;
    if (!_current(body, dataset, generation)) return Future.value();
    final key = (body, dataset);
    final pending = _running[key];
    if (pending != null) {
      return pending.generation == generation
          ? pending.future
          : _afterPrevious(pending.future, body, dataset, generation);
    }
    late final Future<void> result;
    result = _refresh(body, dataset, generation).whenComplete(() {
      if (identical(_running[key]?.future, result)) {
        _running.removeWhere((k, _) => k == key);
      }
    });
    _running[key] = (generation: generation, future: result);
    return result;
  }

  Future<void> _afterPrevious(
    Future<void> previous,
    String body,
    String dataset,
    int generation,
  ) async {
    try {
      await previous;
    } on Object {
      /* A newer source check needs its own request. */
    }
    if (_current(body, dataset, generation)) await refresh(body, dataset);
  }

  /// Uses newly fetched, scoped depths; cached map reads never call this.
  Future<void> refreshMeasuredSources(
    String waterbodyId,
    Map<String, Object?> depths,
  ) async {
    final body = waterbodyId.toLowerCase();
    if (depths['waterbody_id'] is! String ||
        (depths['waterbody_id']! as String).toLowerCase() != body ||
        depths['not_for_navigation'] != true ||
        !{'A', 'B', 'C'}.contains(depths['mode'])) {
      throw const FormatException('Invalid measured relief source context');
    }
    final sources = <String>{};
    if (depths['mode'] == 'A') {
      final datasets = depths['datasets'];
      final zones = depths['zones'];
      if (datasets is! List<Object?> ||
          zones is! Map<String, Object?> ||
          zones['features'] is! List<Object?>) {
        throw const FormatException('Invalid measured relief source list');
      }
      final listed = <String>{};
      for (final dataset in datasets) {
        if (dataset is! Map<String, Object?> || dataset['id'] is! String) {
          throw const FormatException('Invalid measured relief dataset');
        }
        final id = dataset['id']! as String;
        if (id.isEmpty || id.length > 64) {
          throw const FormatException('Invalid measured relief dataset ID');
        }
        listed.add(id);
      }
      for (final zone in zones['features']! as List<Object?>) {
        final properties = zone is Map<String, Object?>
            ? zone['properties']
            : null;
        final dataset = properties is Map<String, Object?>
            ? properties['dataset']
            : null;
        if (dataset is! String || !listed.contains(dataset)) {
          throw const FormatException('Unbound measured relief dataset');
        }
        sources.add(dataset);
      }
    }
    final generation = (_generations[body] ?? 0) + 1;
    _generations[body] = generation;
    _sources[body] = sources;
    await db.transaction(() async {
      if ((_generations[body] ?? 0) != generation) return;
      await (db.delete(db.reliefSnapshotCaches)..where(
            (r) =>
                r.waterbodyId.equals(body) &
                (sources.isEmpty
                    ? const Constant(true)
                    : r.datasetId.isNotIn(sources)),
          ))
          .go();
    });
    for (final dataset in sources.toList()..sort()) {
      if (!_current(body, dataset, generation)) return;
      try {
        await refresh(body, dataset);
      } on AppFailure {
        /* Keep the last checked copy. */
      } on FormatException {
        /* An invalid response must not replace the checked copy. */
      }
    }
  }

  Future<void> _refresh(
    String waterbody,
    String dataset,
    int generation,
  ) async {
    var rootReceived = false;
    try {
      final response = await api.get(
        '/waterbodies/${Uri.encodeComponent(waterbody)}/relief/${Uri.encodeComponent(dataset)}',
      );
      final data = response['data'];
      if (data is! Map<String, Object?>) {
        throw const FormatException('Invalid relief response');
      }
      final now = clock().toUtc();
      final root = ReliefSnapshot.fromJson(
        data,
        waterbodyId: waterbody,
        datasetId: dataset,
        checkedAt: now,
      );
      var sourceIdentity = root.artifact == null
          ? null
          : _sourceIdentity(root.artifact!);
      rootReceived = true;
      final budget = _DownloadBudget();
      final group = <String, Map<String, Object?>>{'waterbody': data};
      final needsParts =
          root.artifact?['status'] == 'scope_too_large' ||
          root.status == 'delivery_too_large' ||
          root.status == 'not_built' ||
          root.status == 'stale';
      if (needsParts && root.availableScopes.isNotEmpty) {
        for (final scope in root.availableScopes) {
          final part = await _download(
            waterbody,
            dataset,
            scope.key,
            generation,
            budget,
          );
          if (part == null) return;
          final parsed = ReliefSnapshot.fromJson(
            part,
            waterbodyId: waterbody,
            datasetId: dataset,
            checkedAt: now,
            scopeKey: scope.key,
          );
          if (part['scope'] != null && !scope.matches(part['scope'])) {
            throw const FormatException('Survey changed during loading');
          }
          if (parsed.status == 'provider_disabled' ||
              parsed.status == 'unsupported_source') {
            group.clear();
            group['waterbody'] = {
              ...data,
              'status': parsed.status,
              'artifact': null,
              'available_scopes': <Object?>[],
            };
            break;
          }
          if (parsed.artifact case final artifact?) {
            final identity = _sourceIdentity(artifact);
            if (sourceIdentity != null && sourceIdentity != identity) {
              throw const FormatException(
                'Relief source changed during loading',
              );
            }
            sourceIdentity = identity;
          }
          group[scope.key] = part;
        }
      } else if (root.status == 'delivery_too_large') {
        final complete = await _download(
          waterbody,
          dataset,
          'waterbody',
          generation,
          budget,
        );
        if (complete == null) return;
        ReliefSnapshot.fromJson(
          complete,
          waterbodyId: waterbody,
          datasetId: dataset,
          checkedAt: now,
        );
        group['waterbody'] = {
          ...complete,
          'available_scopes': data['available_scopes'] ?? <Object?>[],
        };
      }
      final payloads = group.map(
        (key, value) => MapEntry(key, jsonEncode(value)),
      );
      if (payloads.values.fold<int>(
            0,
            (sum, value) => sum + utf8.encode(value).length,
          ) >
          ReliefPages.maximumBytes) {
        throw const FormatException('Relief group exceeds the local budget');
      }
      await db.transaction(() async {
        if (!_current(waterbody, dataset, generation)) return;
        final table = db.reliefSnapshotCaches;
        await (db.delete(table)..where(
              (r) =>
                  r.waterbodyId.equals(waterbody) & r.datasetId.equals(dataset),
            ))
            .go();
        for (final entry in payloads.entries) {
          await db
              .into(table)
              .insert(
                ReliefSnapshotCachesCompanion.insert(
                  waterbodyId: waterbody,
                  datasetId: dataset,
                  scopeKey: Value(entry.key),
                  payload: entry.value,
                  payloadSha256: _digest(entry.value),
                  checkedAt: now,
                ),
              );
        }
        // Evict whole source groups to preserve complete survey sets.
        const bytes = CustomExpression<int>('length(CAST(payload AS BLOB))');
        final rows =
            await (db.selectOnly(table)
                  ..addColumns([table.waterbodyId, table.datasetId, bytes])
                  ..orderBy([
                    OrderingTerm.desc(table.checkedAt),
                    OrderingTerm.asc(table.waterbodyId),
                    OrderingTerm.asc(table.datasetId),
                  ]))
                .get();
        final keep = <(String, String)>{(waterbody, dataset)};
        var count = payloads.length;
        var size = payloads.values.fold<int>(
          0,
          (n, s) => n + utf8.encode(s).length,
        );
        final groups = <(String, String), ({int rows, int bytes})>{};
        for (final row in rows) {
          final key = (
            row.read(table.waterbodyId)!,
            row.read(table.datasetId)!,
          );
          if (key != (waterbody, dataset)) {
            final previous = groups[key] ?? (rows: 0, bytes: 0);
            groups[key] = (
              rows: previous.rows + 1,
              bytes: previous.bytes + row.read(bytes)!,
            );
          }
        }
        for (final entry in groups.entries) {
          if (count + entry.value.rows <= savedLimit &&
              size + entry.value.bytes <= savedBytes) {
            keep.add(entry.key);
            count += entry.value.rows;
            size += entry.value.bytes;
          }
        }
        for (final key in groups.keys.where((key) => !keep.contains(key))) {
          await (db.delete(table)..where(
                (r) =>
                    r.waterbodyId.equals(key.$1) & r.datasetId.equals(key.$2),
              ))
              .go();
        }
      });
    } on ApiFailure catch (error) {
      if (!rootReceived && (error.status == 404 || error.status == 410)) {
        await db.transaction(() async {
          if (!_current(waterbody, dataset, generation)) return;
          await (db.delete(db.reliefSnapshotCaches)..where(
                (r) =>
                    r.waterbodyId.equals(waterbody) &
                    r.datasetId.equals(dataset),
              ))
              .go();
        });
      }
      rethrow;
    }
  }

  Future<Map<String, Object?>?> _download(
    String body,
    String dataset,
    String scope,
    int generation,
    _DownloadBudget budget,
  ) async {
    final pages = ReliefPages(body, dataset, scope);
    while (pages.nextOffset != null) {
      if (!_current(body, dataset, generation)) return null;
      final response = await api.get(
        '/waterbodies/${Uri.encodeComponent(body)}/relief/${Uri.encodeComponent(dataset)}/pages',
        query: {
          if (scope != 'waterbody') 'scope': scope,
          'offset': pages.nextOffset,
          if (pages.revision != null) 'revision': pages.revision,
        },
      );
      final page = response['data'];
      if (page is! Map<String, Object?>) {
        throw const FormatException('Invalid relief page response');
      }
      budget.add(page);
      final result = pages.add(page);
      if (result != null) return result;
    }
    throw const FormatException('Incomplete relief transfer');
  }

  static String _sourceIdentity(Map<String, Object?> artifact) => jsonEncode([
    for (final field in [
      'source_sha256',
      'data_date',
      'licence',
      'attribution',
      'quality',
      'scale',
      'vertical_reference',
      'water_level_adjustment',
    ])
      artifact[field],
  ]);

  static String _digest(String payload) =>
      sha256.convert(utf8.encode(payload)).toString();
}

final reliefRepositoryProvider = Provider<ReliefRepository>(
  (ref) => ReliefRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
  ),
);
final StreamProviderFamily<ReliefSnapshot?, (String, String)>
reliefSnapshotProvider = StreamProvider.autoDispose
    .family<ReliefSnapshot?, (String, String)>(
      (ref, scope) =>
          ref.watch(reliefRepositoryProvider).watch(scope.$1, scope.$2),
    );

final StreamProviderFamily<List<ReliefSnapshot>, (String, String)>
reliefSurveysProvider = StreamProvider.autoDispose
    .family<List<ReliefSnapshot>, (String, String)>(
      (ref, key) =>
          ref.watch(reliefRepositoryProvider).watchSurveys(key.$1, key.$2),
    );

class _DownloadBudget {
  int _pages = 0;
  int _bytes = 0;
  void add(Map<String, Object?> page) {
    _pages++;
    _bytes += utf8.encode(jsonEncode({'data': page})).length;
    if (_pages > ReliefPages.maximumPages ||
        _bytes > ReliefPages.maximumBytes) {
      throw const FormatException('Relief group exceeds the download budget');
    }
  }
}
