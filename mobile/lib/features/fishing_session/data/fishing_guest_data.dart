import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_store.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';

/// Guest adoption preserves facts and creates owner-scoped sync intentions.
class FishingSessionsGuestData implements GuestDataHandler {
  new(this.db, {DateTime Function()? clock}) : clock = clock ?? DateTime.now;
  final DateTime Function() clock;
  final AppDatabase db;
  @override
  Future<void> prepare() async {}
  @override
  Future<bool> hasData() async =>
      await (db.select(db.fishingSessions)
            ..where((r) => r.ownerId.equals(guestUserId))
            ..limit(1))
          .getSingleOrNull() !=
      null;
  Future<FishingTransferConflict?> transferConflict(String accountId) async {
    if (!await _accountMatches(accountId)) return null;
    final guest =
        await (db.select(db.fishingSessions)..where(
              (r) => r.ownerId.equals(guestUserId) & r.status.equals('active'),
            ))
            .getSingleOrNull();
    final account =
        await (db.select(db.fishingSessions)..where(
              (r) => r.ownerId.equals(accountId) & r.status.equals('active'),
            ))
            .getSingleOrNull();
    if (guest == null || account == null || !await _accountMatches(accountId)) {
      return null;
    }
    return FishingTransferConflict(_session(guest), _session(account));
  }

  FishingSession _session(FishingSessionRow row) {
    final value = FishingSession.fromJson(
      jsonDecode(row.payload) as Map<String, Object?>,
    );
    if (value.id != row.id ||
        value.ownerId != row.ownerId ||
        value.status != row.status ||
        value.version != row.version ||
        value.startedAt != row.startedAt ||
        value.endedAt != row.endedAt) {
      throw const FishingTransferConflictException();
    }
    return value;
  }

  FishingSessionEvent _event(FishingEventRow row) {
    final event = FishingSessionEvent.fromJson(
      jsonDecode(row.payload) as Map<String, Object?>,
    );
    if (event.ownerId != row.ownerId ||
        event.id != row.id ||
        event.sessionId != row.sessionId ||
        event.version != row.version ||
        event.localOrdinal != row.localOrdinal ||
        event.deleted != row.deleted ||
        event.type.wire != row.type ||
        event.occurredAt != row.occurredAt) {
      throw const FishingTransferConflictException();
    }
    return event;
  }

  Future<bool> _accountMatches(String id) async {
    if (id.isEmpty || id == guestUserId) return false;
    final rows = await (db.select(
      db.syncState,
    )..where((r) => r.key.isIn(['account', 'session_ending']))).get();
    final values = {for (final row in rows) row.key: row.value};
    if (values['session_ending'] != null) return false;
    try {
      final account = jsonDecode(values['account'] ?? 'null');
      return account is Map<String, Object?> && account['id'] == id;
    } on FormatException {
      return false;
    }
  }

  @override
  Future<void> transferTo(
    String userId, {
    String? keepActiveSessionId,
  }) => db.transaction(() async {
    if (!await _accountMatches(userId)) {
      throw const FishingTransferConflictException();
    }
    final conflict = await transferConflict(userId);
    if (conflict == null && keepActiveSessionId != null) {
      throw const FishingTransferConflictException();
    }
    if (conflict != null) {
      if (keepActiveSessionId != conflict.guest.id &&
          keepActiveSessionId != conflict.account.id) {
        throw const FishingTransferConflictException();
      }
      final loser = keepActiveSessionId == conflict.guest.id
          ? conflict.account
          : conflict.guest;
      final ended = clock().toUtc();
      if (ended.isBefore(loser.startedAt)) {
        throw const FishingTransferConflictException();
      }
      final loserEvents =
          await (db.select(db.fishingEvents)..where(
                (row) =>
                    row.ownerId.equals(loser.ownerId) &
                    row.sessionId.equals(loser.id),
              ))
              .get();
      for (final row in loserEvents) {
        final event = _event(row);
        if (ended.isBefore(event.recordedAt) ||
            (event.pointReceivedAt != null &&
                ended.isBefore(event.pointReceivedAt!))) {
          throw const FishingTransferConflictException();
        }
      }
      final completed = FishingSession(
        id: loser.id,
        ownerId: loser.ownerId,
        version: loser.version + 1,
        startedAt: loser.startedAt,
        endedAt: ended,
        input: loser.input,
        initialSnapshot: loser.initialSnapshot,
      );
      final original =
          await (db.select(db.fishingSessions)..where(
                (r) => r.ownerId.equals(loser.ownerId) & r.id.equals(loser.id),
              ))
              .getSingle();
      final preserved = completed.toJson();
      final source = jsonDecode(original.payload) as Map<String, Object?>;
      for (final key in ['started_at', 'input', 'initial_snapshot']) {
        preserved[key] = source[key];
      }
      await (db.update(db.fishingSessions)..where(
            (r) => r.ownerId.equals(loser.ownerId) & r.id.equals(loser.id),
          ))
          .write(
            FishingSessionsCompanion(
              status: const Value('completed'),
              endedAt: Value(ended),
              version: Value(completed.version),
              payload: Value(jsonEncode(preserved)),
            ),
          );
    }

    final rows = await (db.select(
      db.fishingSessions,
    )..where((r) => r.ownerId.equals(guestUserId))).get();
    for (final row in rows) {
      final old = _session(row);
      if (old.ownerId != guestUserId || old.id != row.id) {
        throw const FormatException('Invalid guest fishing record.');
      }
      final next = FishingSession(
        id: old.id,
        ownerId: userId,
        version: old.version + 1,
        startedAt: old.startedAt,
        endedAt: old.endedAt,
        input: old.input,
        initialSnapshot: old.initialSnapshot,
      );
      await db
          .into(db.fishingSessions)
          .insert(
            row
                .toCompanion(true)
                .copyWith(
                  ownerId: Value(userId),
                  version: Value(next.version),
                  payload: Value(
                    jsonEncode({
                      ...jsonDecode(row.payload) as Map<String, Object?>,
                      'owner_id': userId,
                      'version': next.version,
                    }),
                  ),
                ),
          );
    }
    final events = await (db.select(
      db.fishingEvents,
    )..where((r) => r.ownerId.equals(guestUserId))).get();
    for (final row in events) {
      final event = _event(row);
      final next = event.revise(ownerId: userId);
      await db
          .into(db.fishingEvents)
          .insert(
            row
                .toCompanion(true)
                .copyWith(
                  ownerId: Value(userId),
                  version: Value(next.version),
                  payload: Value(jsonEncode(next.toJson())),
                ),
          );
    }
    final details = await (db.select(
      db.catchDetails,
    )..where((r) => r.ownerId.equals(guestUserId))).get();
    for (final row in details) {
      final old = FishingCatchDetails.fromJson(
        catchObject(jsonDecode(row.payload)),
      );
      if (old.ownerId != row.ownerId ||
          old.eventId != row.eventId ||
          old.sessionId != row.sessionId ||
          old.version != row.version ||
          old.deleted != row.deleted ||
          old.createdAt != row.createdAt ||
          old.updatedAt != row.updatedAt) {
        throw const FishingTransferConflictException();
      }
      final data = old.toJson()
        ..['owner_id'] = userId
        ..['version'] = old.version + 1;
      final next = FishingCatchDetails.fromJson(data);
      await db
          .into(db.catchDetails)
          .insert(
            row
                .toCompanion(true)
                .copyWith(
                  ownerId: Value(userId),
                  version: Value(next.version),
                  payload: Value(jsonEncode(next.toJson())),
                ),
          );
    }
    final placePhotos = await (db.select(
      db.fishingPlacePhotos,
    )..where((r) => r.ownerId.equals(guestUserId))).get();
    for (final row in placePhotos) {
      final photo = FishingPlacePhoto.fromJson(
        catchObject(jsonDecode(row.payload)),
      );
      if (photo.ownerId != guestUserId ||
          photo.id != row.id ||
          photo.mediaId != row.mediaId ||
          photo.sessionId != row.sessionId ||
          photo.version != row.version ||
          photo.deleted != row.deleted) {
        throw const FishingTransferConflictException();
      }
      final value = photo.toJson()
        ..['owner_id'] = userId
        ..['version'] = photo.version + 1;
      await db
          .into(db.fishingPlacePhotos)
          .insert(
            row
                .toCompanion(true)
                .copyWith(
                  ownerId: Value(userId),
                  version: Value(photo.version + 1),
                  payload: Value(jsonEncode(value)),
                ),
          );
    }
    final cameraPoses = await (db.select(
      db.fishingCameraPoses,
    )..where((r) => r.ownerId.equals(guestUserId))).get();
    for (final row in cameraPoses) {
      await db
          .into(db.fishingCameraPoses)
          .insert(row.toCompanion(true).copyWith(ownerId: Value(userId)));
    }
    final completions = await (db.select(
      db.fishingCompletionEvidence,
    )..where((r) => r.ownerId.equals(guestUserId))).get();
    for (final row in completions) {
      final payload = catchObject(jsonDecode(row.payload));
      if (payload['owner_id'] != guestUserId ||
          payload['session_id'] != row.sessionId) {
        throw const FishingTransferConflictException();
      }
      payload['owner_id'] = userId;
      await db
          .into(db.fishingCompletionEvidence)
          .insert(
            row
                .toCompanion(true)
                .copyWith(
                  ownerId: Value(userId),
                  payload: Value(jsonEncode(payload)),
                ),
          );
    }
    final pref = await (db.select(
      db.fishingAutoPreferences,
    )..where((r) => r.ownerId.equals(guestUserId))).getSingleOrNull();
    final accountPref = await (db.select(
      db.fishingAutoPreferences,
    )..where((r) => r.ownerId.equals(userId))).getSingleOrNull();
    if (pref != null && accountPref == null) {
      await db
          .into(db.fishingAutoPreferences)
          .insert(
            pref
                .toCompanion(true)
                .copyWith(
                  ownerId: Value(userId),
                  version: Value(pref.version + 1),
                ),
          );
    }
    // Foreground receipts never transfer/resume observation across identity.
    final links = await (db.select(
      db.catchPhotoLinks,
    )..where((r) => r.ownerId.equals(guestUserId))).get();
    for (final row in links) {
      await db
          .into(db.catchPhotoLinks)
          .insert(row.toCompanion(true).copyWith(ownerId: Value(userId)));
    }
    final gates = await (db.select(
      db.mediaDeletionGuards,
    )..where((r) => r.ownerId.equals(guestUserId))).get();
    for (final row in gates) {
      await db
          .into(db.mediaDeletionGuards)
          .insert(row.toCompanion(true).copyWith(ownerId: Value(userId)));
    }
    if (!await _accountMatches(userId)) {
      throw const FishingTransferConflictException();
    }
    final promptRows = await (db.select(
      db.syncState,
    )..where((row) => row.key.like('no-bite-prompt/v1/guest/%'))).get();
    for (final prompt in promptRows) {
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: prompt.key.replaceFirst(
                'no-bite-prompt/v1/guest/',
                'no-bite-prompt/v1/$userId/',
              ),
              value: prompt.value,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
    await FishingSyncStore(db).transfer(userId);
    await discard();
  });
  @override
  Future<void> discard() => db.transaction(() async {
    await (db.delete(
      db.syncState,
    )..where((row) => row.key.like('no-bite-prompt/v1/guest/%'))).go();
    await (db.delete(
      db.fishingSyncRecords,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.fishingSyncInbox,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.fishingSyncOwners,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.fishingPlacePhotos,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.fishingAutoCandidates,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.fishingCompletionEvidence,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.fishingAutoPreferences,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.catchPhotoLinks,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.catchDetails,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.mediaDeletionGuards,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.fishingEvents,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.fishingSessions,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
  });
}

class FishingTransferConflict {
  const new(this.guest, this.account);
  final FishingSession guest;
  final FishingSession account;
}

class FishingTransferConflictException implements Exception {
  const new();
  @override
  String toString() => 'Fishing session transfer needs confirmation.';
}
