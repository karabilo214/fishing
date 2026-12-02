import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/trips/data/trip_wire.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';

/// SQLite is the source of trip intent and observations, including offline use.
/// A generation invalidates every pending response across account transitions.
class LocalTripStore {
  new(this.db, {required this.isOwner});

  final AppDatabase db;
  final bool Function(String) isOwner;
  int _generation = 0;

  int get generation => _generation;
  void invalidateSession() => _generation++;

  Stream<List<TripDraftRow>> watchDrafts(String ownerId) =>
      (db.select(db.tripDrafts)
            ..where((r) => r.ownerId.equals(ownerId))
            ..orderBy([(r) => OrderingTerm.desc(r.updatedAt)]))
          .watch()
          .asyncMap((rows) async => await _authorised(ownerId) ? rows : []);

  Stream<TripDraftRow?> watchDraft(String ownerId, String id) =>
      (db.select(db.tripDrafts)
            ..where((r) => r.ownerId.equals(ownerId) & r.id.equals(id)))
          .watchSingleOrNull()
          .asyncMap((row) async => await _authorised(ownerId) ? row : null);

  Future<bool> saveDraft({
    required String ownerId,
    required String id,
    required Map<String, Object?> payload,
    required DateTime updatedAt,
  }) {
    final generation = _generation;
    return db.transaction(() async {
      if (!await _authorised(ownerId) || generation != _generation) {
        return false;
      }
      final previous =
          await (db.select(db.tripDrafts)
                ..where((r) => r.ownerId.equals(ownerId) & r.id.equals(id)))
              .getSingleOrNull();
      await db
          .into(db.tripDrafts)
          .insertOnConflictUpdate(
            TripDraftsCompanion.insert(
              ownerId: ownerId,
              id: id,
              payload: jsonEncode(payload),
              updatedAt: updatedAt.toUtc(),
            ),
          );
      if (ownerId != guestUserId) {
        final draft = TripDraft.fromJson(payload);
        final wire = tripWireDraft(draft);
        Map<String, Object?>? oldWire;
        try {
          if (previous != null) {
            oldWire = tripWireDraft(
              TripDraft.fromJson(
                jsonDecode(previous.payload) as Map<String, Object?>,
              ),
            );
          }
        } on Object {
          oldWire = null;
        }
        final changes = <String, Object?>{
          for (final entry in wire.entries)
            if (oldWire == null ||
                jsonEncode(oldWire[entry.key]) != jsonEncode(entry.value))
              entry.key: entry.value,
        };
        if (changes.isNotEmpty || previous == null) {
          await SyncQueue(db).enqueueUpsert(
            entity: tripEntity,
            recordId: id,
            baseVersion: previous?.version,
            data: {...tripWireRecord(draft), 'draft': changes},
          );
        }
      }
      return true;
    });
  }

  /// Reconciles a field edit against the latest intent under one DB lock.
  /// Unlike creation, an edit never recreates a deleted draft.
  Future<bool> updateDraft(
    String ownerId,
    String id,
    TripDraft? Function(TripDraft) change,
  ) {
    final generation = _generation;
    return db.transaction(() async {
      if (!await _authorised(ownerId) || generation != _generation) {
        return false;
      }
      final row =
          await (db.select(db.tripDrafts)
                ..where((r) => r.ownerId.equals(ownerId) & r.id.equals(id)))
              .getSingleOrNull();
      if (row == null || generation != _generation) return false;
      late final TripDraft latest;
      try {
        latest = TripDraft.fromJson(
          jsonDecode(row.payload) as Map<String, Object?>,
        );
      } on Object {
        return false;
      }
      if (latest.ownerId != ownerId || latest.id != id) return false;
      final updated = change(latest);
      if (updated == null || generation != _generation) return false;
      if (updated.id != id || updated.ownerId != ownerId) {
        throw ArgumentError('A trip edit cannot change its identity or owner.');
      }
      return await saveDraft(
        ownerId: ownerId,
        id: id,
        payload: updated.toJson(),
        updatedAt: updated.updatedAt,
      );
    });
  }

  Stream<TripFactSnapshotRow?> watchFacts(
    String ownerId,
    String tripId,
    String contextKey,
  ) =>
      (db.select(db.tripFactSnapshots)..where(
            (r) =>
                r.ownerId.equals(ownerId) &
                r.tripId.equals(tripId) &
                r.contextKey.equals(contextKey),
          ))
          .watchSingleOrNull()
          .asyncMap((row) async => await _authorised(ownerId) ? row : null);

  Future<bool> canRefresh({
    required String ownerId,
    required String tripId,
    required String expectedDraftPayload,
    required int requestGeneration,
  }) => db.transaction(() async {
    if (requestGeneration != _generation || !await _authorised(ownerId)) {
      return false;
    }
    final row =
        await (db.select(db.tripDrafts)
              ..where((r) => r.ownerId.equals(ownerId) & r.id.equals(tripId)))
            .getSingleOrNull();
    return row?.payload == expectedDraftPayload &&
        requestGeneration == _generation &&
        isOwner(ownerId);
  });

  /// The caller captures [requestGeneration] BEFORE starting the request.
  /// An edited/deleted draft cannot be repopulated by the old response.
  Future<bool> saveFacts({
    required String ownerId,
    required String tripId,
    required String contextKey,
    required int requestGeneration,
    required String expectedDraftPayload,
    required Map<String, Object?> payload,
    required DateTime fetchedAt,
  }) => db.transaction(() async {
    if (requestGeneration != _generation || !await _authorised(ownerId)) {
      return false;
    }
    final draft =
        await (db.select(db.tripDrafts)
              ..where((r) => r.ownerId.equals(ownerId) & r.id.equals(tripId)))
            .getSingleOrNull();
    if (draft?.payload != expectedDraftPayload ||
        requestGeneration != _generation) {
      return false;
    }
    await db
        .into(db.tripFactSnapshots)
        .insertOnConflictUpdate(
          TripFactSnapshotsCompanion.insert(
            ownerId: ownerId,
            tripId: tripId,
            contextKey: contextKey,
            payload: jsonEncode(payload),
            fetchedAt: fetchedAt.toUtc(),
          ),
        );
    return true;
  });

  Future<void> deleteDraft(String ownerId, String id) =>
      db.transaction(() async {
        if (!await _authorised(ownerId)) return;
        final previous =
            await (db.select(db.tripDrafts)
                  ..where((r) => r.ownerId.equals(ownerId) & r.id.equals(id)))
                .getSingleOrNull();
        if (ownerId != guestUserId && previous != null) {
          await SyncQueue(db).enqueueUpsert(
            entity: tripEntity,
            recordId: id,
            baseVersion: previous.version,
            data: {'deleted': true},
          );
        }
        await (db.delete(
          db.tripFactSnapshots,
        )..where((r) => r.ownerId.equals(ownerId) & r.tripId.equals(id))).go();
        await (db.delete(
          db.tripDrafts,
        )..where((r) => r.ownerId.equals(ownerId) & r.id.equals(id))).go();
      });

  Future<bool> _authorised(String ownerId) async {
    if (!isOwner(ownerId)) return false;
    final rows = await (db.select(
      db.syncState,
    )..where((r) => r.key.isIn(['account', 'guest_mode']))).get();
    if (!isOwner(ownerId)) return false;
    final values = {for (final row in rows) row.key: row.value};
    if (ownerId == guestUserId) {
      return values['account'] == null && values['guest_mode'] == '1';
    }
    try {
      final account = jsonDecode(values['account'] ?? 'null');
      return account is Map<String, Object?> && account['id'] == ownerId;
    } on FormatException {
      return false;
    }
  }
}
