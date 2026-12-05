import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_snapshot_builder.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_store.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

part 'fishing_event_repository.dart';

final fishingOwnerProvider = Provider<String?>(
  (ref) => ref.watch(mediaOwnerContextProvider).ownerId,
);
final fishingSessionRepositoryProvider = Provider<FishingSessionRepository>((
  ref,
) {
  final repo = FishingSessionRepository(
    ref.watch(appDatabaseProvider),
    isOwner: (owner) => ref.read(mediaOwnerContextProvider).ownerId == owner,
    epoch: () => ref.read(mediaOwnerContextProvider).sessionEpoch,
  );
  ref.onDispose(repo.dispose);
  return repo;
});
// The explicit family arguments define their public provider types.
// ignore: specify_nonobvious_property_types
final activeFishingSessionProvider = StreamProvider.autoDispose
    .family<FishingSession?, String>((ref, owner) {
      ref.watch(mediaOwnerContextProvider);
      return ref.watch(fishingSessionRepositoryProvider).watchActive(owner);
    });
// The family has explicit result and argument types.
// ignore: specify_nonobvious_property_types
final fishingSessionsProvider = StreamProvider.autoDispose
    .family<List<FishingSession>, String>((ref, owner) {
      ref.watch(mediaOwnerContextProvider);
      return ref.watch(fishingSessionRepositoryProvider).watchAll(owner);
    });
typedef FishingSessionKey = ({String owner, String id});
// The typed key identifies one owner-scoped session.
// ignore: specify_nonobvious_property_types
final fishingSessionProvider = StreamProvider.autoDispose
    .family<FishingSession?, FishingSessionKey>((ref, key) {
      ref.watch(mediaOwnerContextProvider);
      return ref
          .watch(fishingSessionRepositoryProvider)
          .watchById(key.owner, key.id);
    });

class FishingSessionRepository with _FishingEventsRepository {
  new(
    this.db, {
    required this.isOwner,
    required this.epoch,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;
  @override
  final AppDatabase db;
  final bool Function(String) isOwner;
  @override
  final int Function() epoch;
  @override
  final DateTime Function() clock;
  @override
  bool _closed = false;
  void dispose() {
    _closed = true;
    _pendingPointFixes.clear();
  }

  @override
  Future<bool> _authorised(String owner) async {
    if (_closed || !isOwner(owner)) return false;
    final rows =
        await (db.select(db.syncState)..where(
              (r) => r.key.isIn(['account', 'guest_mode', 'session_ending']),
            ))
            .get();
    if (_closed || !isOwner(owner)) return false;
    final values = {for (final r in rows) r.key: r.value};
    if (values['session_ending'] != null) return false;
    if (owner == guestUserId) {
      return values['account'] == null && values['guest_mode'] == '1';
    }
    try {
      final account = jsonDecode(values['account'] ?? 'null');
      return account is Map<String, Object?> && account['id'] == owner;
    } on FormatException {
      return false;
    }
  }

  @override
  Future<String?> _generation() async =>
      await (db.select(db.syncState)
            ..where((r) => r.key.equals('session_generation')))
          .map((r) => r.value)
          .getSingleOrNull();
  @override
  FishingSession? _decode(FishingSessionRow row) {
    try {
      final value = FishingSession.fromJson(
        jsonDecode(row.payload) as Map<String, Object?>,
      );
      return value.id == row.id &&
              value.ownerId == row.ownerId &&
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

  Stream<List<FishingSession>> watchAll(
    String owner, {
    int? limit,
    int offset = 0,
    String? id,
    bool activeOnly = false,
  }) {
    final captured = epoch();
    return db
        .customSelect(
          'SELECT 1 AS fishing_sessions_changed',
          readsFrom: {db.fishingSessions, db.syncState},
        )
        .watch()
        .asyncMap((_) async {
          if (captured != epoch() || !await _authorised(owner)) {
            return <FishingSession>[];
          }
          final query = (db.select(db.fishingSessions)
            ..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.status.isNotValue('deleted') &
                  (id == null ? const Constant(true) : r.id.equals(id)) &
                  (activeOnly
                      ? r.status.equals('active')
                      : const Constant(true)),
            )
            ..orderBy([
              (r) => OrderingTerm.desc(r.startedAt),
              (r) => OrderingTerm.desc(r.id),
            ]));
          if (limit != null) query.limit(limit, offset: offset);
          final rows = await query.get();
          if (captured != epoch() || !await _authorised(owner)) {
            return <FishingSession>[];
          }
          return [
            for (final row in rows)
              if (_decode(row) case final FishingSession value) value,
          ];
        });
  }

  /// Retains local history and queues a terminal, owner-scoped tombstone.
  Future<bool> deleteSession(String owner, String id) async {
    final captured = epoch();
    final generation = await _generation();
    return await db.transaction(() async {
      if (captured != epoch() ||
          generation != await _generation() ||
          !await _authorised(owner)) {
        return false;
      }
      final row =
          await (db.select(db.fishingSessions)
                ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
              .getSingleOrNull();
      if (row == null || row.status == 'deleted') return false;
      final store = FishingSyncStore(db);
      await store.session(owner, id);
      final record = await store.read(owner, 'fishing_session', id);
      if (record == null) return false;
      await store.record(owner, 'fishing_session', id, {
        ...jsonDecode(record.payload) as Map<String, Object?>,
        'deleted': true,
      });
      await (db.update(db.fishingSessions)
            ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
          .write(const FishingSessionsCompanion(status: Value('deleted')));
      await (db.delete(
        db.syncState,
      )..where((row) => row.key.equals(fishingRigKey(owner, id)))).go();
      _cancelSessionFixes(owner, id);
      if (captured != epoch() ||
          generation != await _generation() ||
          !await _authorised(owner)) {
        throw const _FishingWriteCancelled();
      }
      return true;
    });
  }

  Stream<FishingSession?> watchActive(String owner) => watchAll(
    owner,
    activeOnly: true,
    limit: 1,
  ).map((rows) => rows.firstOrNull);
  Stream<FishingSession?> watchById(String owner, String id) =>
      watchAll(owner, id: id, limit: 1).map((rows) => rows.firstOrNull);
  Future<FishingStartResult?> startOrResume(
    String owner,
    FishingStartInput input,
  ) => _startOrResume(owner, input);
  Future<FishingStartResult?> startOrResumeWithPlacePhoto(
    String owner,
    FishingStartInput input, {
    required CameraMediaReceipt receipt,
    required MediaRepository media,
    required Future<void> Function(FishingSession session) writePhoto,
  }) => _startOrResume(
    owner,
    input,
    photoReceipt: receipt,
    photoMedia: media,
    writePhoto: writePhoto,
  );
  Future<bool> _photoLinked(
    FishingSession session,
    CameraMediaReceipt receipt,
  ) async {
    final rows =
        await (db.select(db.fishingPlacePhotos)..where(
              (r) =>
                  r.ownerId.equals(session.ownerId) &
                  r.sessionId.equals(session.id) &
                  r.mediaId.equals(receipt.mediaId) &
                  r.deleted.equals(false),
            ))
            .get();
    for (final row in rows) {
      try {
        final photo = FishingPlacePhoto.fromJson(
          catchObject(jsonDecode(row.payload)),
        );
        if (photo.ownerId == row.ownerId &&
            photo.id == row.id &&
            photo.version == row.version &&
            photo.sessionId == session.id &&
            photo.mediaId == receipt.mediaId &&
            photo.localProcessedSha256 == receipt.localProcessedSha256 &&
            !photo.deleted &&
            photo.source == 'camera') {
          return true;
        }
      } on Object {
        return false;
      }
    }
    return false;
  }

  Future<FishingStartResult?> _startOrResume(
    String owner,
    FishingStartInput input, {
    CameraMediaReceipt? photoReceipt,
    MediaRepository? photoMedia,
    Future<void> Function(FishingSession session)? writePhoto,
  }) async {
    if (_closed) return null;
    final captured = epoch();
    final generation = await _generation();
    if (captured != epoch() || !await _authorised(owner)) return null;
    try {
      return await db.transaction(() async {
        if (captured != epoch() ||
            generation != await _generation() ||
            !await _authorised(owner)) {
          return null;
        }
        final old =
            await (db.select(db.fishingSessions)..where(
                  (r) => r.ownerId.equals(owner) & r.status.equals('active'),
                ))
                .getSingleOrNull();
        Future<void> attach(FishingSession session) async {
          if (photoReceipt == null) return;
          if (photoMedia == null ||
              writePhoto == null ||
              !await photoMedia.cameraReceiptCurrent(owner, photoReceipt)) {
            throw const _FishingWriteCancelled();
          }
          await writePhoto(session);
          if (!await _photoLinked(session, photoReceipt) ||
              !await photoMedia.cameraReceiptCurrent(owner, photoReceipt) ||
              captured != epoch() ||
              generation != await _generation() ||
              !await _authorised(owner)) {
            throw const _FishingWriteCancelled();
          }
        }

        if (old != null) {
          final value = _decode(old);
          if (value == null) return null;
          await attach(value);
          if (captured != epoch() ||
              generation != await _generation() ||
              !await _authorised(owner)) {
            throw const _FishingWriteCancelled();
          }
          return FishingStartResult(session: value, created: false);
        }
        if (input.photoContext && photoReceipt == null) return null;
        final now = clock().toUtc();
        final snapshot = await FishingSnapshotBuilder(db)
            .capture(owner, input, now);
        if (captured != epoch() ||
            generation != await _generation() ||
            !await _authorised(owner)) {
          return null;
        }
        final session = FishingSession(
          id: const Uuid().v4(),
          ownerId: owner,
          version: 1,
          startedAt: now,
          input: input,
          initialSnapshot: snapshot,
        );
        await _write(session);
        await attach(session);
        if (captured != epoch() ||
            generation != await _generation() ||
            !await _authorised(owner)) {
          throw const _FishingWriteCancelled();
        }
        return FishingStartResult(session: session, created: true);
      });
    } on _FishingWriteCancelled {
      return null;
    }
  }

  Future<FishingSession?> complete(String owner, String id) async {
    if (_closed) return null;
    final captured = epoch();
    final generation = await _generation();
    if (captured != epoch() || !await _authorised(owner)) return null;
    try {
      return await db.transaction(() async {
        if (captured != epoch() ||
            generation != await _generation() ||
            !await _authorised(owner)) {
          return null;
        }
        final row =
            await (db.select(db.fishingSessions)
                  ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
                .getSingleOrNull();
        if (row == null) return null;
        final old = _decode(row);
        if (old == null || old.endedAt != null) return old;
        final now = clock().toUtc();
        if (now.isBefore(old.startedAt) ||
            !await _canCompleteAfterEvents(owner, id, now)) {
          return null;
        }
        final next = FishingSession(
          id: old.id,
          ownerId: owner,
          version: old.version + 1,
          startedAt: old.startedAt,
          endedAt: now,
          input: old.input,
          initialSnapshot: old.initialSnapshot,
        );
        if (captured != epoch() ||
            generation != await _generation() ||
            !await _authorised(owner)) {
          return null;
        }
        await _write(next);
        _cancelSessionFixes(owner, id);
        if (captured != epoch() ||
            generation != await _generation() ||
            !await _authorised(owner)) {
          throw const _FishingWriteCancelled();
        }
        return next;
      });
    } on _FishingWriteCancelled {
      return null;
    }
  }

  Future<void> _write(FishingSession value) async {
    final original =
        await (db.select(db.fishingSessions)..where(
              (r) => r.ownerId.equals(value.ownerId) & r.id.equals(value.id),
            ))
            .getSingleOrNull();
    final payload = value.toJson();
    if (original != null) {
      final immutable = jsonDecode(original.payload) as Map<String, Object?>;
      for (final key in ['started_at', 'input', 'initial_snapshot']) {
        payload[key] = immutable[key];
      }
    }
    await db
        .into(db.fishingSessions)
        .insertOnConflictUpdate(
          FishingSessionsCompanion.insert(
            ownerId: value.ownerId,
            id: value.id,
            status: value.status,
            payload: jsonEncode(payload),
            version: value.version,
            startedAt: value.startedAt,
            endedAt: Value(value.endedAt),
          ),
        );
    await FishingSyncStore(db).session(value.ownerId, value.id);
  }
}

class _FishingWriteCancelled implements Exception {
  const new();
}

// The family uses the existing owner/session key and a typed local activity.
// ignore: specify_nonobvious_property_types
final fishingSessionActivityProvider = StreamProvider.autoDispose
    .family<FishingSessionActivity?, FishingSessionKey>((ref, key) {
      ref.watch(mediaOwnerContextProvider);
      return ref
          .watch(fishingSessionRepositoryProvider)
          .watchActivity(key.owner, key.id);
    });
