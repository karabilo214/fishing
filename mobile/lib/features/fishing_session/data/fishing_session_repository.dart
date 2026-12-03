import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_snapshot_builder.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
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

  Stream<List<FishingSession>> watchAll(String owner) {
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
          final rows =
              await (db.select(db.fishingSessions)
                    ..where((r) => r.ownerId.equals(owner))
                    ..orderBy([(r) => OrderingTerm.desc(r.startedAt)]))
                  .get();
          if (captured != epoch() || !await _authorised(owner)) {
            return <FishingSession>[];
          }
          return [
            for (final row in rows)
              if (_decode(row) case final FishingSession value) value,
          ];
        });
  }

  Stream<FishingSession?> watchActive(String owner) =>
      watchAll(owner)
          .map((rows) => rows.where((r) => r.status == 'active').firstOrNull);
  Stream<FishingSession?> watchById(String owner, String id) =>
      watchAll(owner).map((rows) => rows.where((r) => r.id == id).firstOrNull);
  Future<FishingStartResult?> startOrResume(
    String owner,
    FishingStartInput input,
  ) async {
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
        if (old != null) {
          final value = _decode(old);
          return value == null
              ? null
              : FishingStartResult(session: value, created: false);
        }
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
    await db
        .into(db.fishingSessions)
        .insertOnConflictUpdate(
          FishingSessionsCompanion.insert(
            ownerId: value.ownerId,
            id: value.id,
            status: value.status,
            payload: jsonEncode(value.toJson()),
            version: value.version,
            startedAt: value.startedAt,
            endedAt: Value(value.endedAt),
          ),
        );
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
