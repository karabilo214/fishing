import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fish_recognition/data/fish_recognition_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_store.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/media/data/local_media_references.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef CatchPhotoAttachmentValidator =
    Future<List<CatchPhotoBinding>> Function(String owner, List<String> ids);
final catchPhotoAttachmentValidatorProvider =
    Provider<CatchPhotoAttachmentValidator>(
      (ref) => (owner, ids) async {
        final assets = await ref
            .read(localMediaReferencesProvider)
            .validateNewAttachments(owner, ids);
        return [
          for (final asset in assets)
            CatchPhotoBinding(
              mediaId: asset.id,
              localProcessedSha256: asset.processed!.sha256,
              canonicalSourceSha256: _canonical(asset.remote),
            ),
        ];
      },
    );
String? _canonical(Map<String, Object?>? remote) {
  final variants = remote?['variants'];
  if (variants is List<Object?>) {
    for (final raw in variants) {
      if (raw is Map<String, Object?> &&
          raw['variant'] == 'processed' &&
          raw['sha256'] is String) {
        return raw['sha256']! as String;
      }
    }
  }
  return null;
}

final catchRepositoryProvider = Provider<CatchRepository>((ref) {
  final repo = CatchRepository(
    ref.watch(appDatabaseProvider),
    sessions: ref.watch(fishingSessionRepositoryProvider),
    isOwner: (owner) => ref.read(mediaOwnerContextProvider).ownerId == owner,
    epoch: () => ref.read(mediaOwnerContextProvider).sessionEpoch,
    validateNewCatchPhotos: (owner, ids) =>
        ref.read(catchPhotoAttachmentValidatorProvider)(owner, ids),
    recognitions: () => ref.read(fishRecognitionRepositoryProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});
typedef CatchDetailsKey = ({String owner, String eventId});
// The family has explicit result and owner/event key types.
// ignore: specify_nonobvious_property_types
final catchDetailsProvider = StreamProvider.autoDispose
    .family<FishingCatchDetails?, CatchDetailsKey>((ref, key) {
      ref.watch(mediaOwnerContextProvider);
      return ref.watch(catchRepositoryProvider).watch(key.owner, key.eventId);
    });

class _CatchRejected implements Exception {
  const new(this.status);
  final CatchSaveStatus status;
}

class CatchRepository {
  new(
    this.db, {
    required this.sessions,
    required this.isOwner,
    required this.epoch,
    required this.validateNewCatchPhotos,
    this.recognitions,
    DateTime Function()? clock,
  }) : clock = clock ?? sessions.clock;
  final AppDatabase db;
  final FishingSessionRepository sessions;
  final bool Function(String) isOwner;
  final int Function() epoch;
  final CatchPhotoAttachmentValidator validateNewCatchPhotos;
  final FishRecognitionRepository Function()? recognitions;
  final DateTime Function() clock;
  bool _closed = false;
  void dispose() => _closed = true;
  Future<bool> _allowed(String owner) async {
    if (_closed || !isOwner(owner)) return false;
    final rows =
        await (db.select(db.syncState)..where(
              (r) => r.key.isIn(['account', 'guest_mode', 'session_ending']),
            ))
            .get();
    if (_closed || !isOwner(owner)) return false;
    final data = {for (final row in rows) row.key: row.value};
    if (data.containsKey('session_ending')) return false;
    if (owner == 'guest') {
      return data['account'] == null && data['guest_mode'] == '1';
    }
    try {
      final account = jsonDecode(data['account'] ?? 'null');
      return account is Map<String, Object?> && account['id'] == owner;
    } on FormatException {
      return false;
    }
  }

  Future<String?> _generation() async =>
      await (db.select(db.syncState)
            ..where((r) => r.key.equals('session_generation')))
          .map((r) => r.value)
          .getSingleOrNull();
  Future<void> _guard(String owner, int captured, String? generation) async {
    if (captured != epoch() ||
        generation != await _generation() ||
        !await _allowed(owner)) {
      throw const _CatchRejected(CatchSaveStatus.unavailable);
    }
  }

  FishingCatchDetails? _decode(CatchDetailRow row) {
    try {
      final detail = FishingCatchDetails.fromJson(
        catchObject(jsonDecode(row.payload)),
      );
      return detail.ownerId == row.ownerId &&
              detail.eventId == row.eventId &&
              detail.sessionId == row.sessionId &&
              detail.version == row.version &&
              detail.deleted == row.deleted &&
              detail.createdAt == row.createdAt &&
              detail.updatedAt == row.updatedAt
          ? detail
          : null;
    } on Object {
      return null;
    }
  }

  Future<CatchDetailRow?> _row(String owner, String event) =>
      (db.select(db.catchDetails)
            ..where((r) => r.ownerId.equals(owner) & r.eventId.equals(event)))
          .getSingleOrNull();
  Future<FishingCatchDetails?> read(String owner, String eventId) async {
    final captured = epoch();
    if (!await _allowed(owner)) return null;
    final row = await _row(owner, eventId);
    if (captured != epoch() || !await _allowed(owner)) return null;
    return row == null ? null : _decode(row);
  }

  Stream<FishingCatchDetails?> watch(String owner, String eventId) {
    final captured = epoch();
    return db
        .customSelect(
          'SELECT 1 AS owned_catch_details_changed',
          readsFrom: {db.catchDetails, db.syncState},
        )
        .watch()
        .asyncMap(
          (_) async => captured == epoch() ? await read(owner, eventId) : null,
        );
  }

  String _hash(Object? data) =>
      sha256.convert(utf8.encode(jsonEncode(data))).toString();
  Future<CatchRecognitionSelection?> prepareRecognition(
    String owner,
    String recognitionId,
  ) async {
    final captured = epoch();
    if (!await _allowed(owner)) return null;
    final generation = await _generation();
    try {
      return await db.transaction(() async {
        await _guard(owner, captured, generation);
        final value = await _recognition(owner, recognitionId);
        await _validatePhotos(
          owner,
          [value.snapshot.mediaId],
          expectedCanonical: {
            value.snapshot.mediaId: value.snapshot.sourceSha256,
          },
        );
        await _guard(owner, captured, generation);
        return value;
      });
    } on _CatchRejected {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<CatchRecognitionSelection> _recognition(
    String owner,
    String id, {
    CatchRecognitionRef? expected,
  }) async {
    final repo = recognitions?.call();
    if (repo == null) {
      throw const _CatchRejected(CatchSaveStatus.referencesUnavailable);
    }
    final saved = await repo.read(owner, id);
    if (saved == null ||
        saved.phase != 'succeeded' ||
        saved.answer == null ||
        !await repo.sourceCurrent(saved)) {
      throw const _CatchRejected(CatchSaveStatus.referencesUnavailable);
    }
    final review = await repo.watchReview(owner, id).first;
    if (review == null ||
        review['scientific_name'] is! String ||
        (review['scientific_name']! as String).trim().isEmpty) {
      throw const _CatchRejected(CatchSaveStatus.referencesUnavailable);
    }
    final confirmed = catchInstant(review['confirmed_at']);
    final ref = CatchRecognitionRef(
      recognitionId: id,
      expectedRecognitionSha256: _hash(saved.toJson()),
      expectedReviewSha256: _hash(review),
    );
    if (expected != null &&
        (ref.expectedRecognitionSha256 != expected.expectedRecognitionSha256 ||
            ref.expectedReviewSha256 != expected.expectedReviewSha256)) {
      throw const _CatchRejected(CatchSaveStatus.conflict);
    }
    final result = saved.answer!.result;
    final output = catchObject(result['recognition']);
    return CatchRecognitionSelection(
      ref: ref,
      snapshot: CatchAiSnapshot({
        'schema_version': 'catch-ai-snapshot/v1',
        'recognition_id': id,
        'media_id': saved.mediaId,
        'source_sha256': saved.sourceSha256,
        'task_version': result['task_version'],
        'checked_at': result['checked_at'],
        'confirmed_at': confirmed.toIso8601String(),
        'recognition_sha256': ref.expectedRecognitionSha256,
        'review_sha256': ref.expectedReviewSha256,
        'identification': output['identification'],
        'alternatives': output['alternatives'],
        'length': output['length'],
        'weight': output['weight'],
        'status': output['status'],
        'data_quality': output['data_quality'],
        'warnings': result['warnings'],
        'reviewed_species': {
          'scientific_name': review['scientific_name'],
          'species_id': review['species_id'],
          'catalogue_version': review['catalogue_version'],
        },
      }),
    );
  }

  Future<List<CatchPhotoBinding>> _validatePhotos(
    String owner,
    List<String> ids, {
    Map<String, String> expectedCanonical = const {},
  }) async {
    if (ids.isEmpty) return [];
    try {
      final result = await validateNewCatchPhotos(owner, ids);
      if (result.map((r) => r.mediaId).toSet().length != ids.length ||
          !result.map((r) => r.mediaId).toSet().containsAll(ids) ||
          result.any(
            (r) =>
                expectedCanonical.containsKey(r.mediaId) &&
                r.canonicalSourceSha256 != expectedCanonical[r.mediaId],
          )) {
        throw const _CatchRejected(CatchSaveStatus.referencesUnavailable);
      }
      return result;
    } on FormatException {
      throw const _CatchRejected(CatchSaveStatus.referencesUnavailable);
    }
  }

  Future<List<Map<String, Object?>>> _tackle(
    String owner,
    List<String> ids,
    FishingCatchDetails? old,
  ) async {
    final result = <Map<String, Object?>>[];
    for (final id in ids) {
      final previous = old?.tackleSnapshots
          .where((r) => r['id'] == id)
          .firstOrNull;
      if (previous != null) {
        result.add(previous);
        continue;
      }
      final row =
          await (db.select(db.tackleItems)
                ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
              .getSingleOrNull();
      if (row == null) {
        throw const _CatchRejected(CatchSaveStatus.referencesUnavailable);
      }
      try {
        final item = TackleItem.fromJson(catchObject(jsonDecode(row.payload)));
        if (item.ownerId != owner || item.id != id) {
          throw const _CatchRejected(CatchSaveStatus.referencesUnavailable);
        }
        result.add({
          'id': id,
          'name': item.name,
          'category': item.category.name,
        });
      } on FormatException {
        throw const _CatchRejected(CatchSaveStatus.referencesUnavailable);
      }
    }
    return result;
  }

  Future<FishingSessionEvent?> _event(
    String owner,
    String session,
    String id,
  ) async {
    final row =
        await (db.select(db.fishingEvents)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.sessionId.equals(session) &
                  r.id.equals(id),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    try {
      final event = FishingSessionEvent.fromJson(
        catchObject(jsonDecode(row.payload)),
      );
      return event.ownerId == owner &&
              event.id == id &&
              event.sessionId == session &&
              event.version == row.version &&
              event.type.wire == row.type &&
              event.deleted == row.deleted &&
              event.localOrdinal == row.localOrdinal &&
              event.occurredAt == row.occurredAt
          ? event
          : null;
    } on Object {
      return null;
    }
  }

  Future<CatchSaveResult> save(
    String owner,
    String sessionId,
    String eventId, {
    required CatchDetailsInput input,
    required int? baseVersion,
    bool createEvent = false,
    CatchRecognitionRef? applyRecognition,
    bool clearRecognition = false,
  }) async {
    if (_closed) return const CatchSaveResult(CatchSaveStatus.unavailable);
    final captured = epoch();
    final generation = await _generation();
    final fingerprint = _hash({
      'input': input.toJson(),
      'recognition': applyRecognition?.toJson(),
    });
    try {
      return await db.transaction(() async {
        await _guard(owner, captured, generation);
        final row = await _row(owner, eventId);
        final old = row == null ? null : _decode(row);
        if (row != null && old == null) {
          throw const _CatchRejected(CatchSaveStatus.unavailable);
        }
        if (old?.deleted == true) {
          throw const _CatchRejected(CatchSaveStatus.eventDeleted);
        }
        if (old != null && old.sessionId != sessionId) {
          throw const _CatchRejected(CatchSaveStatus.unavailable);
        }
        if (old != null &&
            baseVersion == null &&
            old.version == 1 &&
            old.initialSaveFingerprint == fingerprint) {
          return CatchSaveResult(CatchSaveStatus.saved, details: old);
        }
        if (old?.version != baseVersion) {
          return CatchSaveResult(CatchSaveStatus.conflict, details: old);
        }
        var event = await _event(owner, sessionId, eventId);
        if (event != null &&
            (event.deleted || event.type != FishingEventType.catchMark)) {
          throw const _CatchRejected(CatchSaveStatus.eventDeleted);
        }
        if (event == null && !createEvent) {
          throw const _CatchRejected(CatchSaveStatus.unavailable);
        }
        final selection = applyRecognition == null
            ? null
            : await _recognition(
                owner,
                applyRecognition.recognitionId,
                expected: applyRecognition,
              );
        final ai =
            selection?.snapshot ?? (clearRecognition ? null : old?.aiSnapshot);
        final wanted = {...input.photoIds, if (ai != null) ai.mediaId};
        final previous = {
          for (final binding in old?.photoBindings ?? <CatchPhotoBinding>[])
            binding.mediaId: binding,
        };
        final newIds = wanted.where((id) => !previous.containsKey(id)).toSet();
        if (selection != null) newIds.add(selection.snapshot.mediaId);
        final bindings = await _validatePhotos(
          owner,
          newIds.toList(),
          expectedCanonical: selection == null
              ? const {}
              : {selection.snapshot.mediaId: selection.snapshot.sourceSha256},
        );
        final byId = {...previous, for (final b in bindings) b.mediaId: b};
        final photos = [
          for (final id in wanted)
            if (byId[id] != null) byId[id]!,
        ];
        if (photos.length != wanted.length) {
          throw const _CatchRejected(CatchSaveStatus.referencesUnavailable);
        }
        final tackle = await _tackle(owner, input.tackleIds, old);
        await _guard(owner, captured, generation);
        if (event == null) {
          event = await sessions.recordCatchForDetails(
            owner,
            sessionId,
            eventId: eventId,
          );
          if (event == null) {
            throw const _CatchRejected(CatchSaveStatus.unavailable);
          }
        }
        final time = clock().toUtc();
        if (time.isBefore(event.recordedAt) ||
            old != null && time.isBefore(old.updatedAt)) {
          throw const _CatchRejected(CatchSaveStatus.unavailable);
        }
        final detail = FishingCatchDetails(
          ownerId: owner,
          sessionId: sessionId,
          eventId: eventId,
          version: (old?.version ?? 0) + 1,
          input: input,
          createdAt: old?.createdAt ?? time,
          updatedAt: time,
          aiSnapshot: ai,
          tackleSnapshots: tackle,
          photoBindings: photos,
          initialSaveFingerprint: old?.initialSaveFingerprint ?? fingerprint,
        );
        await _write(detail);
        await _links(detail);
        await _guard(owner, captured, generation);
        return CatchSaveResult(CatchSaveStatus.saved, details: detail);
      });
    } on _CatchRejected catch (error) {
      return CatchSaveResult(error.status);
    } on FormatException {
      return const CatchSaveResult(CatchSaveStatus.referencesUnavailable);
      // Malformed recognition JSON must fail before any event commits.
      // ignore: avoid_catching_errors
    } on TypeError {
      return const CatchSaveResult(CatchSaveStatus.referencesUnavailable);
    }
  }

  Future<CatchSaveResult> delete(
    String owner,
    String sessionId,
    String eventId, {
    required int? baseVersion,
  }) async {
    if (_closed) return const CatchSaveResult(CatchSaveStatus.unavailable);
    final captured = epoch();
    final generation = await _generation();
    try {
      return await db.transaction(() async {
        await _guard(owner, captured, generation);
        final row = await _row(owner, eventId);
        final old = row == null ? null : _decode(row);
        if (row != null && old == null) {
          throw const _CatchRejected(CatchSaveStatus.unavailable);
        }
        if (old?.version != baseVersion) {
          return CatchSaveResult(CatchSaveStatus.conflict, details: old);
        }
        if (old != null && old.sessionId != sessionId) {
          throw const _CatchRejected(CatchSaveStatus.unavailable);
        }
        final deletionTime = clock().toUtc();
        if (old != null && deletionTime.isBefore(old.updatedAt)) {
          throw const _CatchRejected(CatchSaveStatus.unavailable);
        }
        final event = await _event(owner, sessionId, eventId);
        if (event == null || event.type != FishingEventType.catchMark) {
          throw const _CatchRejected(CatchSaveStatus.unavailable);
        }
        if (old?.deleted == true || event.deleted) {
          return CatchSaveResult(CatchSaveStatus.eventDeleted, details: old);
        }
        final next = event.revise(deleted: true);
        await (db.update(
          db.fishingEvents,
        )..where((r) => r.ownerId.equals(owner) & r.id.equals(eventId))).write(
          FishingEventsCompanion(
            version: Value(next.version),
            deleted: const Value(true),
            payload: Value(jsonEncode(next.toJson())),
          ),
        );
        FishingCatchDetails? deleted;
        if (old != null) {
          deleted = FishingCatchDetails(
            ownerId: owner,
            sessionId: sessionId,
            eventId: eventId,
            version: old.version + 1,
            input: old.input,
            createdAt: old.createdAt,
            updatedAt: deletionTime,
            deleted: true,
            aiSnapshot: old.aiSnapshot,
            tackleSnapshots: old.tackleSnapshots,
            photoBindings: old.photoBindings,
            initialSaveFingerprint: old.initialSaveFingerprint,
          );
          await _write(deleted);
        }
        await (db.delete(db.catchPhotoLinks)..where(
              (r) => r.ownerId.equals(owner) & r.eventId.equals(eventId),
            ))
            .go();
        await FishingSyncStore(db)
            .event(owner, eventId, mutationAt: deletionTime);
        await _guard(owner, captured, generation);
        return CatchSaveResult(CatchSaveStatus.saved, details: deleted);
      });
    } on _CatchRejected catch (error) {
      return CatchSaveResult(error.status);
    }
  }

  Future<void> _write(FishingCatchDetails detail) async {
    await db
        .into(db.catchDetails)
        .insertOnConflictUpdate(
          CatchDetailsCompanion.insert(
            ownerId: detail.ownerId,
            eventId: detail.eventId,
            sessionId: detail.sessionId,
            version: detail.version,
            deleted: detail.deleted,
            payload: jsonEncode(detail.toJson()),
            createdAt: detail.createdAt,
            updatedAt: detail.updatedAt,
          ),
        );
    await FishingSyncStore(db)
        .event(detail.ownerId, detail.eventId, mutationAt: detail.updatedAt);
  }

  Future<void> _links(FishingCatchDetails detail) async {
    await (db.delete(db.catchPhotoLinks)..where(
          (r) =>
              r.ownerId.equals(detail.ownerId) &
              r.eventId.equals(detail.eventId),
        ))
        .go();
    if (detail.deleted) return;
    final photoIds = detail.input.photoIds;
    final ai = detail.aiSnapshot?.mediaId;
    final ids = {...photoIds, ?ai};
    await db.batch((batch) {
      for (final id in ids) {
        batch.insert(
          db.catchPhotoLinks,
          CatchPhotoLinksCompanion.insert(
            ownerId: detail.ownerId,
            eventId: detail.eventId,
            mediaId: id,
            scope: id == ai
                ? (photoIds.contains(id) ? 'both' : 'ai_source')
                : 'photo',
            position: Value(
              photoIds.contains(id) ? photoIds.indexOf(id) : null,
            ),
          ),
        );
      }
    });
  }
}
