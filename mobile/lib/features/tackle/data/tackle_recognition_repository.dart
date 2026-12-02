import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/network/problem_details.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/domain/tackle_recognition.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

final recognitionOwnerProvider = Provider<String?>((ref) {
  final access = ref.watch(mediaOwnerContextProvider);
  return access.cloudAllowed ? access.ownerId : null;
});
final tackleRecognitionRepositoryProvider =
    Provider<TackleRecognitionRepository>((ref) {
      final repo = TackleRecognitionRepository(
        ref.watch(appDatabaseProvider),
        ref.watch(apiClientProvider),
        ref.watch(mediaRepositoryProvider),
        context: () => ref.read(mediaOwnerContextProvider),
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
// Explicit family type arguments define the public provider type.
// ignore: specify_nonobvious_property_types
final tackleRecognitionsProvider = StreamProvider.autoDispose
    .family<List<SavedTackleRecognition>, String>((ref, owner) {
      ref.watch(mediaOwnerContextProvider);
      return ref.watch(tackleRecognitionRepositoryProvider).watchAll(owner);
    });

class TackleRecognitionRepository {
  new(this.db, this.api, this.media, {required this.context});
  final AppDatabase db;
  final ApiClient api;
  final MediaRepository media;
  final MediaOwnerContext Function() context;
  final Set<CancelToken> _tokens = {};
  final Set<String> _busy = {};
  int _generation = 0;
  bool _closed = false;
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
      generation == _generation &&
      context().ownerId == owner &&
      context().sessionEpoch == epoch &&
      context().cloudAllowed;
  Future<bool> allowed(String owner, int epoch, int generation) async {
    if (!valid(owner, epoch, generation)) return false;
    final rows = await (db.select(
      db.syncState,
    )..where((row) => row.key.isIn(['account', 'session_ending']))).get();
    if (!valid(owner, epoch, generation) ||
        rows.any((row) => row.key == 'session_ending')) {
      return false;
    }
    final account = rows.where((row) => row.key == 'account').firstOrNull;
    if (account == null) return false;
    final value = jsonDecode(account.value) as Map<String, Object?>;
    return value['id'] == owner && value['email_verified'] == true;
  }

  SavedTackleRecognition? decode(TackleRecognitionRow row) {
    try {
      return SavedTackleRecognition.fromJson(
        row.id,
        row.ownerId,
        jsonDecode(row.payload) as Map<String, Object?>,
      );
    } on Object {
      return null;
    }
  }

  Stream<List<SavedTackleRecognition>> watchAll(String owner) {
    final epoch = context().sessionEpoch;
    final generation = _generation;
    return (db.select(db.tackleRecognitions)
          ..where((row) => row.ownerId.equals(owner))
          ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)]))
        .watch()
        .asyncMap(
          (rows) async => await allowed(owner, epoch, generation)
              ? [
                  for (final row in rows)
                    if (decode(row) case final SavedTackleRecognition saved)
                      saved,
                ]
              : [],
        );
  }

  Future<SavedTackleRecognition?> read(String owner, String id) async {
    final epoch = context().sessionEpoch;
    final generation = _generation;
    if (!await allowed(owner, epoch, generation)) return null;
    final row =
        await (db.select(db.tackleRecognitions)
              ..where((row) => row.ownerId.equals(owner) & row.id.equals(id)))
            .getSingleOrNull();
    return row != null && valid(owner, epoch, generation) ? decode(row) : null;
  }

  Future<String?> sourceSha(String owner, String id) async {
    final asset = await media.read(owner, id);
    if (asset == null || asset.remoteDeleted || asset.remote?['id'] != id) {
      return null;
    }
    final variants = asset.remote?['variants'];
    if (variants is! List<Object?>) return null;
    for (final variant in variants) {
      if (variant is Map<String, Object?> &&
          variant['variant'] == 'processed') {
        final hash = variant['sha256'];
        if (hash is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
          return hash;
        }
      }
    }
    return null;
  }

  Future<bool> sourceCurrent(SavedTackleRecognition saved) async =>
      await sourceSha(saved.owner, saved.mediaId) == saved.sourceSha256;
  Future<void> store(
    SavedTackleRecognition saved,
    int epoch,
    int generation, {
    bool create = false,
  }) => db.transaction(() async {
    if (!await allowed(saved.owner, epoch, generation)) return;
    if (!create) {
      final existing =
          await (db.select(db.tackleRecognitions)..where(
                (row) =>
                    row.ownerId.equals(saved.owner) & row.id.equals(saved.id),
              ))
              .getSingleOrNull();
      if (existing == null) return;
    }
    await db
        .into(db.tackleRecognitions)
        .insertOnConflictUpdate(
          TackleRecognitionsCompanion.insert(
            ownerId: saved.owner,
            id: saved.id,
            payload: jsonEncode(saved.toJson()),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
    if (!valid(saved.owner, epoch, generation)) {
      throw const FormatException('Recognition session changed.');
    }
  });
  Future<String?> start(String mediaId, String language) async {
    if (_closed) return null;
    final access = context();
    final owner = access.ownerId;
    if (owner == null || !_busy.add('start:$owner:$mediaId')) return null;
    final generation = _generation;
    try {
      if (!await allowed(owner, access.sessionEpoch, generation)) return null;
      final hash = await sourceSha(owner, mediaId);
      if (hash == null || !valid(owner, access.sessionEpoch, generation)) {
        return null;
      }
      final rows = await (db.select(
        db.tackleRecognitions,
      )..where((row) => row.ownerId.equals(owner))).get();
      final pending = [
        for (final row in rows)
          if (decode(row) case final SavedTackleRecognition value)
            if (value.mediaId == mediaId &&
                value.language == language &&
                value.sourceSha256 == hash &&
                value.pending)
              value,
      ];
      final saved =
          pending.firstOrNull ??
          SavedTackleRecognition(
            id: const Uuid().v4(),
            owner: owner,
            mediaId: mediaId,
            sourceSha256: hash,
            language: language,
            phase: 'waiting',
          );
      if (pending.isEmpty) {
        await store(saved, access.sessionEpoch, generation, create: true);
      }
      if (!valid(owner, access.sessionEpoch, generation)) return null;
      await submit(owner, saved.id);
      return saved.id;
    } finally {
      _busy.remove('start:$owner:$mediaId');
    }
  }

  Future<void> submit(String owner, String id) =>
      _send(owner, id, allowPost: true);
  Future<void> poll(String owner, String id) =>
      _send(owner, id, allowPost: false);
  Future<void> _send(String owner, String id, {required bool allowPost}) async {
    if (_closed || !_busy.add(id)) return;
    final epoch = context().sessionEpoch;
    final generation = _generation;
    final token = CancelToken();
    _tokens.add(token);
    SavedTackleRecognition? saved;
    String? responseOperationId;
    try {
      saved = await read(owner, id);
      if (saved == null ||
          !saved.pending ||
          saved.operationId == null && !allowPost) {
        return;
      }
      if (!await allowed(owner, epoch, generation)) return;
      if (!await sourceCurrent(saved)) {
        await store(
          SavedTackleRecognition(
            id: saved.id,
            owner: owner,
            mediaId: saved.mediaId,
            sourceSha256: saved.sourceSha256,
            language: saved.language,
            operationId: saved.operationId,
            phase: 'failed',
            errorCode: 'recognition_source_unavailable',
          ),
          epoch,
          generation,
        );
        return;
      }
      if (!valid(owner, epoch, generation)) return;
      final options = Options(
        followRedirects: false,
        headers: {
          'X-Account-Scope': sha256.convert(utf8.encode(owner)).toString(),
          if (saved.operationId == null) 'Idempotency-Key': saved.id,
        },
      );
      final response = saved.operationId == null
          ? await api.dio.post<Map<String, Object?>>(
              '/tackle/recognize',
              data: {'media_id': saved.mediaId, 'language': saved.language},
              options: options,
              cancelToken: token,
            )
          : await api.dio.get<Map<String, Object?>>(
              '/operations/${saved.operationId}',
              options: options,
              cancelToken: token,
            );
      if (!await allowed(owner, epoch, generation)) return;
      if (!await sourceCurrent(saved)) {
        await store(
          SavedTackleRecognition(
            id: saved.id,
            owner: owner,
            mediaId: saved.mediaId,
            sourceSha256: saved.sourceSha256,
            language: saved.language,
            operationId: saved.operationId,
            phase: 'failed',
            errorCode: 'recognition_source_unavailable',
          ),
          epoch,
          generation,
        );
        return;
      }
      if (!valid(owner, epoch, generation)) return;
      final data = response.data?['data'];
      if (data is! Map<String, Object?> ||
          data['type'] != 'ai.tackle_recognition' ||
          data['id'] is! String ||
          !RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
              .hasMatch(data['id']! as String) ||
          !const [
            'pending',
            'running',
            'succeeded',
            'failed',
          ].contains(data['status'])) {
        throw const FormatException('Invalid recognition operation.');
      }
      if (saved.operationId != null && data['id'] != saved.operationId) {
        throw const FormatException('Foreign recognition operation.');
      }
      responseOperationId = data['id']! as String;
      final result = data['result'];
      if (data['status'] == 'succeeded') {
        if (result is! Map<String, Object?>) {
          throw const FormatException('Missing recognition result.');
        }
        TackleRecognitionAnswer.fromJson(
          result,
          mediaId: saved.mediaId,
          sourceSha256: saved.sourceSha256,
        );
      }
      final error = data['error'];
      await store(
        SavedTackleRecognition(
          id: saved.id,
          owner: owner,
          mediaId: saved.mediaId,
          sourceSha256: saved.sourceSha256,
          language: saved.language,
          operationId: data['id']! as String,
          phase: data['status']! as String,
          errorCode: error is Map<String, Object?>
              ? error['code'] as String?
              : null,
          result: data['status'] == 'succeeded'
              ? result! as Map<String, Object?>
              : null,
        ),
        epoch,
        generation,
      );
    } on Object catch (error) {
      if (saved == null || !valid(owner, epoch, generation)) return;
      final failure = toAppFailure(error);
      final invalidResponse =
          error is FormatException &&
          (saved.operationId != null || responseOperationId != null);
      final terminal =
          invalidResponse ||
          failure is ApiFailure &&
              const [
                'ai_provider_unavailable',
                'quota_exhausted',
                'email_not_verified',
                'forbidden',
                'not_found',
                'validation_failed',
              ].contains(failure.code);
      await store(
        SavedTackleRecognition(
          id: saved.id,
          owner: owner,
          mediaId: saved.mediaId,
          sourceSha256: saved.sourceSha256,
          language: saved.language,
          operationId: saved.operationId ?? responseOperationId,
          phase: terminal
              ? 'failed'
              : saved.operationId == null
              ? 'uncertain'
              : saved.phase,
          errorCode: invalidResponse
              ? 'response_invalid'
              : failure is ApiFailure
              ? failure.code
              : 'network_unknown',
          result: saved.result,
        ),
        epoch,
        generation,
      );
    } finally {
      _tokens.remove(token);
      _busy.remove(id);
    }
  }

  Future<void> refreshPending() async {
    if (_closed) return;
    final owner = context().ownerId;
    if (owner == null) return;
    final rows = await (db.select(
      db.tackleRecognitions,
    )..where((row) => row.ownerId.equals(owner))).get();
    for (final row in rows) {
      final saved = decode(row);
      if (saved != null && saved.pending && saved.operationId != null) {
        await poll(owner, saved.id);
      }
    }
  }
}

/// Disabled in isolated/test apps unless their composition explicitly enables it.
final tackleRecognitionRecoveryEnabledProvider = Provider<bool>((ref) => false);
final tackleRecognitionCoordinatorProvider =
    Provider<TackleRecognitionCoordinator>(
      (ref) => TackleRecognitionCoordinator(
        () =>
            ref.mounted ? ref.read(tackleRecognitionRepositoryProvider) : null,
        enabled: ref.watch(tackleRecognitionRecoveryEnabledProvider),
      ),
    );

class TackleRecognitionCoordinator {
  const new(this.getRepository, {required this.enabled});
  final TackleRecognitionRepository? Function() getRepository;
  final bool enabled;
  Future<void> resume() async {
    if (!enabled) return;
    try {
      await getRepository()?.refreshPending();
    } on Object {
      /* Retry free reconciliation on a later resume. */
    }
  }
}
