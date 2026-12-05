import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/network/problem_details.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/no_bite/domain/no_bite.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

final noBiteRepositoryProvider = Provider<NoBiteRepository>((ref) {
  final repo = NoBiteRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
    context: () => ref.read(mediaOwnerContextProvider),
    synchronize: () async {
      await ref.read(syncEngineProvider).sync();
    },
    selection: (owner, session) async {
      final preferences = ref.read(fishingSpeciesSuggestionsRepositoryProvider);
      final selected = await preferences.watchContext(owner, session).first;
      final target = await preferences.watchTarget(owner).first;
      return {
        if (selected != null) ...{
          'waterbody_id': selected.waterbodyId,
          'selected_point': selected.point == null
              ? null
              : {
                  'latitude': selected.point!.latitude,
                  'longitude': selected.point!.longitude,
                },
        },
        'target_species': ?target,
      };
    },
  );
  ref
    ..listen(mediaOwnerContextProvider, (old, next) {
      if (old?.ownerId != next.ownerId ||
          old?.sessionEpoch != next.sessionEpoch ||
          old?.cloudAllowed != next.cloudAllowed) {
        repo.invalidate();
      }
    })
    ..onDispose(repo.dispose);
  return repo;
});
typedef NoBiteScope = ({String owner, String session});
// The family arguments explicitly define the public result and key types.
// ignore: specify_nonobvious_property_types
final noBiteAnalysesProvider = StreamProvider.autoDispose
    .family<List<SavedNoBiteAnalysis>, NoBiteScope>((ref, key) {
      ref.watch(mediaOwnerContextProvider);
      return ref.watch(noBiteRepositoryProvider).watch(key.owner, key.session);
    });

/// Explicit POST only. Unknown delivery retains its intent key.
/// Polling never POSTs.
class NoBiteRepository {
  new(
    this.db,
    this.api, {
    required this.context,
    this.selection,
    this.synchronize,
  });
  final AppDatabase db;
  final ApiClient api;
  final MediaOwnerContext Function() context;
  final Future<void> Function()? synchronize;
  final Future<Map<String, Object?>> Function(String, String)? selection;
  final _tokens = <CancelToken>{};
  final _busy = <String>{};
  int _generation = 0;
  bool _closed = false;
  static String prefix(String owner) => 'no-bite/v1/$owner/';
  String _key(SavedNoBiteAnalysis saved) => '${prefix(saved.owner)}${saved.id}';
  void invalidate() {
    _generation++;
    for (final token in _tokens) {
      token.cancel();
    }
    _tokens.clear();
  }

  void dispose() {
    _closed = true;
    invalidate();
  }

  bool valid(String owner, int epoch, int generation) =>
      !_closed &&
      context().ownerId == owner &&
      context().sessionEpoch == epoch &&
      generation == _generation;
  Future<bool> allowed(
    String owner,
    int epoch,
    int generation, {
    bool cloud = true,
  }) async {
    if (!valid(owner, epoch, generation) || cloud && !context().cloudAllowed) {
      return false;
    }
    final rows =
        await (db.select(db.syncState)..where(
              (r) => r.key.isIn(['account', 'guest_mode', 'session_ending']),
            ))
            .get();
    if (!valid(owner, epoch, generation) ||
        rows.any((r) => r.key == 'session_ending')) {
      return false;
    }
    final values = {for (final r in rows) r.key: r.value};
    if (!cloud && owner == 'guest') {
      return values['account'] == null && values['guest_mode'] == '1';
    }
    try {
      final account = jsonDecode(values['account'] ?? 'null');
      return account is Map<String, Object?> &&
          account['id'] == owner &&
          (!cloud || account['email_verified'] == true);
    } on Object {
      return false;
    }
  }

  Future<FishingSession?> _session(
    String owner,
    String id, {
    bool active = false,
  }) async {
    final row =
        await (db.select(db.fishingSessions)
              ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
            .getSingleOrNull();
    if (row == null ||
        row.status == 'deleted' ||
        active && row.status != 'active') {
      return null;
    }
    try {
      final value = FishingSession.fromJson(
        jsonDecode(row.payload) as Map<String, Object?>,
      );
      return value.ownerId == owner &&
              value.id == id &&
              value.version == row.version &&
              value.status == row.status &&
              value.startedAt == row.startedAt &&
              value.endedAt == row.endedAt
          ? value
          : null;
    } on Object {
      return null;
    }
  }

  SavedNoBiteAnalysis? _decode(SyncStateData row, String owner) {
    try {
      final saved = SavedNoBiteAnalysis.fromJson(
        jsonDecode(row.value) as Map<String, Object?>,
      );
      return saved.owner == owner && _key(saved) == row.key ? saved : null;
    } on Object {
      return null;
    }
  }

  Stream<List<SavedNoBiteAnalysis>> watch(String owner, String sessionId) {
    final epoch = context().sessionEpoch;
    final generation = _generation;
    return db
        .customSelect(
          'SELECT 1 AS no_bite_changed',
          readsFrom: {db.syncState, db.fishingSessions},
        )
        .watch()
        .asyncMap((_) async {
          if (!await allowed(owner, epoch, generation, cloud: false) ||
              await _session(owner, sessionId) == null) {
            return [];
          }
          final rows = await (db.select(
            db.syncState,
          )..where((r) => r.key.like('${prefix(owner)}%'))).get();
          if (!valid(owner, epoch, generation)) return [];
          final records = [
            for (final row in rows)
              if (_decode(row, owner) case final SavedNoBiteAnalysis saved)
                if (saved.sessionId == sessionId) saved,
          ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return records;
        });
  }

  Future<SavedNoBiteAnalysis?> read(String owner, String id) async {
    final epoch = context().sessionEpoch;
    final generation = _generation;
    if (!await allowed(owner, epoch, generation, cloud: false)) return null;
    final row = await (db.select(
      db.syncState,
    )..where((r) => r.key.equals('${prefix(owner)}$id'))).getSingleOrNull();
    final saved = row == null ? null : _decode(row, owner);
    return saved != null &&
            await _session(owner, saved.sessionId) != null &&
            valid(owner, epoch, generation)
        ? saved
        : null;
  }

  Future<void> _store(SavedNoBiteAnalysis saved, int epoch, int generation) =>
      db.transaction(() async {
        if (!await allowed(saved.owner, epoch, generation) ||
            await _session(saved.owner, saved.sessionId) == null) {
          return;
        }
        await db
            .into(db.syncState)
            .insertOnConflictUpdate(
              SyncStateCompanion.insert(
                key: _key(saved),
                value: jsonEncode(saved.toJson()),
              ),
            );
        if (!valid(saved.owner, epoch, generation)) {
          throw const FormatException('Session changed during analysis save.');
        }
      });
  Future<bool> claimPrompt(
    String owner,
    String sessionId,
    DateTime now, {
    required bool Function() visible,
  }) => db.transaction(() async {
    final epoch = context().sessionEpoch;
    final generation = _generation;
    if (!visible() || !await allowed(owner, epoch, generation, cloud: false)) {
      return false;
    }
    final current = await _session(owner, sessionId, active: true);
    if (current == null) return false;
    final rows =
        await (db.select(db.fishingEvents)..where(
              (r) => r.ownerId.equals(owner) & r.sessionId.equals(sessionId),
            ))
            .get();
    final events = <FishingSessionEvent>[];
    try {
      for (final row in rows) {
        final event = FishingSessionEvent.fromJson(
          jsonDecode(row.payload) as Map<String, Object?>,
        );
        if (event.ownerId != owner ||
            event.sessionId != sessionId ||
            event.id != row.id ||
            event.version != row.version ||
            event.type.wire != row.type ||
            event.deleted != row.deleted) {
          return false;
        }
        events.add(event);
      }
    } on Object {
      return false;
    }
    if (!noBitePromptDue(current, events, now)) return false;
    final key = 'no-bite-prompt/v1/$owner/$sessionId';
    if (await (db.select(
          db.syncState,
        )..where((r) => r.key.equals(key))).getSingleOrNull() !=
        null) {
      return false;
    }
    if (!visible() || !await allowed(owner, epoch, generation, cloud: false)) {
      return false;
    }
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: key, value: '1'));
    if (!visible() || !valid(owner, epoch, generation)) {
      throw const FormatException('Prompt context changed.');
    }
    return true;
  });
  Future<bool> sourceReady(String owner, String sessionId) => db.transaction(
    () async {
      final epoch = context().sessionEpoch;
      final generation = _generation;
      if (!await allowed(owner, epoch, generation, cloud: false)) return false;
      final parent =
          await (db.select(db.fishingSyncRecords)..where(
                (r) =>
                    r.ownerId.equals(owner) &
                    r.entity.equals('fishing_session') &
                    r.recordId.equals(sessionId),
              ))
              .getSingleOrNull();
      bool ready(FishingSyncRecordRow? row) =>
          row != null &&
          row.serverVersion != null &&
          !row.dirty &&
          row.conflict == null &&
          row.opId == null;
      if (!ready(parent)) return false;
      final events =
          await (db.select(db.fishingEvents)..where(
                (r) => r.ownerId.equals(owner) & r.sessionId.equals(sessionId),
              ))
              .get();
      for (final event in events) {
        final row =
            await (db.select(db.fishingSyncRecords)..where(
                  (r) =>
                      r.ownerId.equals(owner) &
                      r.entity.equals('fishing_event') &
                      r.recordId.equals(event.id),
                ))
                .getSingleOrNull();
        if (!ready(row)) return false;
      }
      return valid(owner, epoch, generation);
    },
  );
  Future<String?> start(String owner, String sessionId, String language) async {
    final epoch = context().sessionEpoch;
    final generation = _generation;
    final lock = '$owner/$sessionId/$language';
    if (!_busy.add(lock)) return null;
    try {
      if (!await allowed(owner, epoch, generation) ||
          await _session(owner, sessionId, active: true) == null) {
        return null;
      }
      final rows = await (db.select(
        db.syncState,
      )..where((r) => r.key.like('${prefix(owner)}%'))).get();
      final selected =
          await selection?.call(owner, sessionId) ?? <String, Object?>{};
      final pending = [
        for (final row in rows)
          if (_decode(row, owner) case final SavedNoBiteAnalysis saved)
            if (saved.sessionId == sessionId &&
                saved.language == language &&
                saved.requestContext['target_species'] ==
                    selected['target_species'] &&
                saved.pending)
              saved,
      ];
      if (!valid(owner, epoch, generation)) return null;
      await synchronize?.call();
      if (!await allowed(owner, epoch, generation)) return null;
      if (await _session(owner, sessionId, active: true) == null) return null;
      if (!await sourceReady(owner, sessionId)) throw const NoBiteSyncPending();
      final saved =
          pending.firstOrNull ??
          SavedNoBiteAnalysis(
            id: const Uuid().v4(),
            owner: owner,
            sessionId: sessionId,
            language: language,
            phase: 'waiting',
            createdAt: DateTime.now().toUtc(),
            requestContext:
                jsonDecode(jsonEncode(selected)) as Map<String, Object?>,
          );
      await _store(saved, epoch, generation);
      if (!valid(owner, epoch, generation)) return null;
      await _send(owner, saved.id, post: true, synchronized: true);
      return saved.id;
    } finally {
      _busy.remove(lock);
    }
  }

  Future<void> submit(String owner, String id) => _send(owner, id, post: true);
  Future<void> poll(String owner, String id) => _send(owner, id, post: false);
  Future<void> _send(
    String owner,
    String id, {
    required bool post,
    bool synchronized = false,
  }) async {
    if (!_busy.add(id)) return;
    final epoch = context().sessionEpoch;
    final generation = _generation;
    final token = CancelToken();
    _tokens.add(token);
    SavedNoBiteAnalysis? saved;
    String? receivedId;
    try {
      saved = await read(owner, id);
      if (saved == null ||
          !saved.pending ||
          saved.operationId == null && !post ||
          !await allowed(owner, epoch, generation)) {
        return;
      }
      if (saved.operationId == null) {
        if (!synchronized) await synchronize?.call();
        if (!await allowed(owner, epoch, generation)) return;
        if (!await sourceReady(owner, saved.sessionId)) {
          throw const NoBiteSyncPending();
        }
      }
      final options = Options(
        followRedirects: false,
        headers: {
          'X-Account-Scope': sha256.convert(utf8.encode(owner)).toString(),
          if (saved.operationId == null) 'Idempotency-Key': saved.id,
        },
      );
      final response = saved.operationId == null
          ? await api.dio.post<Map<String, Object?>>(
              '/sessions/${saved.sessionId}/no-bite',
              data: {
                'language': saved.language,
                if (saved.requestContext.isNotEmpty)
                  'context': saved.requestContext,
              },
              options: options,
              cancelToken: token,
            )
          : await api.dio.get<Map<String, Object?>>(
              '/operations/${saved.operationId}',
              options: options,
              cancelToken: token,
            );
      if (!await allowed(owner, epoch, generation)) return;
      final data = response.data?['data'];
      if (data is! Map<String, Object?> ||
          data['type'] != 'ai.no_bite_analysis' ||
          data['id'] is! String ||
          !RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
              .hasMatch(data['id']! as String) ||
          !const [
            'pending',
            'running',
            'succeeded',
            'failed',
          ].contains(data['status']) ||
          saved.operationId != null && saved.operationId != data['id']) {
        throw const FormatException('Invalid session analysis operation.');
      }
      receivedId = data['id']! as String;
      final result = data['result'];
      if (data['status'] == 'succeeded' && result is! Map<String, Object?>) {
        throw const FormatException('Missing session analysis result.');
      }
      final error = data['error'];
      final updated = saved.update(
        phase: data['status']! as String,
        operationId: receivedId,
        result: data['status'] == 'succeeded'
            ? result! as Map<String, Object?>
            : null,
        errorCode: error is Map<String, Object?>
            ? error['code'] as String?
            : null,
      )..answer;
      await _store(updated, epoch, generation);
    } on Object catch (error) {
      if (saved == null || !valid(owner, epoch, generation)) return;
      final failure = toAppFailure(error);
      final terminal =
          error is FormatException ||
          error is TypeError ||
          failure is ApiFailure &&
              const [
                'ai_provider_unavailable',
                'ai_response_invalid',
                'quota_exhausted',
                'email_not_verified',
                'forbidden',
                'not_found',
                'conflict',
                'validation_failed',
                'idempotency_key_invalid',
                'idempotency_key_reused',
                'idempotency_key_required',
              ].contains(failure.code);
      await _store(
        saved.update(
          phase: terminal
              ? 'failed'
              : saved.operationId == null
              ? 'uncertain'
              : saved.phase,
          operationId: receivedId,
          errorCode: error is NoBiteSyncPending
              ? 'sync_pending'
              : terminal
              ? 'analysis_unavailable'
              : 'network_unknown',
        ),
        epoch,
        generation,
      );
    } finally {
      _tokens.remove(token);
      _busy.remove(id);
    }
  }
}

class NoBiteSyncPending implements Exception {
  const new();
  @override
  String toString() => 'Fishing history has not finished synchronizing.';
}
