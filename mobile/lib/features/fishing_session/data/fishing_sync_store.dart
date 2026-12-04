import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_wire.dart';
import 'package:uuid/uuid.dart';

/// Durable owner-scoped journal, independent of sign-out's transient outbox.
class FishingSyncStore {
  const new(this.db);
  final AppDatabase db;

  Future<String?> accountOwner() async {
    final rows =
        await (db.select(db.syncState)..where(
              (r) => r.key.isIn(['account', 'guest_mode', 'session_ending']),
            ))
            .get();
    final values = {for (final row in rows) row.key: row.value};
    if (values.containsKey('session_ending') || values['guest_mode'] == '1') {
      return null;
    }
    try {
      return fishingObject(jsonDecode(values['account'] ?? 'null'))['id']
          as String?;
    } on Object {
      return null;
    }
  }

  Future<FishingSyncRecordRow?> read(String owner, String entity, String id) =>
      (db.select(db.fishingSyncRecords)..where(
            (r) =>
                r.ownerId.equals(owner) &
                r.entity.equals(entity) &
                r.recordId.equals(id),
          ))
          .getSingleOrNull();

  Future<void> record(
    String owner,
    String entity,
    String id,
    Map<String, Object?> data, {
    DateTime? at,
  }) async {
    final value = validateFishingWire(owner, entity, id, data);
    final old = await read(owner, entity, id);
    if (old != null && fishingJsonEqual(jsonDecode(old.payload), value)) return;
    var conflict = old?.conflict;
    var failures = old?.failureHistory ?? '[]';
    if (entity == fishingSessionEntity &&
        fishingObject(value['session'])['ended_at'] != null &&
        conflict != null) {
      final variant = fishingObject(jsonDecode(conflict));
      if (variant['active_conflict'] == true) {
        failures = jsonEncode(
          (jsonDecode(failures) as List<Object?>)
            ..add({'choice': variant, 'code': 'local_session_completed'}),
        );
        conflict = null;
      }
    }
    await db
        .into(db.fishingSyncRecords)
        .insertOnConflictUpdate(
          FishingSyncRecordsCompanion.insert(
            ownerId: owner,
            entity: entity,
            recordId: id,
            payload: jsonEncode(value),
            dirty: const Value(true),
            updatedAt: (at ?? DateTime.now()).toUtc(),
            baseline: Value(old?.baseline),
            serverVersion: Value(old?.serverVersion),
            opId: Value(old?.opId),
            sentPayload: Value(old?.sentPayload),
            conflict: Value(conflict),
            failureHistory: Value(failures),
          ),
        );
  }

  Future<void> session(String owner, String id) async {
    final row =
        await (db.select(db.fishingSessions)
              ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
            .getSingleOrNull();
    if (row == null) return;
    final evidence =
        await (db.select(db.fishingCompletionEvidence)
              ..where((r) => r.ownerId.equals(owner) & r.sessionId.equals(id)))
            .getSingleOrNull();
    await record(owner, fishingSessionEntity, id, {
      'session': jsonDecode(row.payload),
      'completion_evidence': evidence == null
          ? null
          : jsonDecode(evidence.payload),
      if (row.status == 'deleted') 'deleted': true,
    });
  }

  Future<void> event(String owner, String id, {DateTime? mutationAt}) async {
    final row =
        await (db.select(db.fishingEvents)
              ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
            .getSingleOrNull();
    if (row == null) return;
    final detail =
        await (db.select(db.catchDetails)
              ..where((r) => r.ownerId.equals(owner) & r.eventId.equals(id)))
            .getSingleOrNull();
    final old = await read(owner, fishingEventEntity, id);
    final previous = old == null
        ? null
        : fishingObject(jsonDecode(old.payload));
    final ownerRow = await ownerState(owner);
    final event = fishingObject(jsonDecode(row.payload));
    await record(owner, fishingEventEntity, id, {
      'event': event,
      'catch_details': detail == null ? null : jsonDecode(detail.payload),
      'photo_ids': previous?['photo_ids'] ?? <String>[],
      'origin_device_id': previous?['origin_device_id'] ?? ownerRow.deviceId,
      'mutation_recorded_at':
          (mutationAt ??
                  detail?.updatedAt ??
                  DateTime.parse(event['recorded_at']! as String))
              .toUtc()
              .toIso8601String(),
    }, at: mutationAt);
  }

  Future<void> photo(String owner, String id) async {
    final row =
        await (db.select(db.fishingPlacePhotos)
              ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
            .getSingleOrNull();
    if (row == null) return;
    final old = await read(owner, fishingPlacePhotoEntity, id);
    final previous = old == null
        ? null
        : fishingObject(jsonDecode(old.payload));
    await record(owner, fishingPlacePhotoEntity, id, {
      'photo': jsonDecode(row.payload),
      'media_id': previous?['media_id'],
    });
  }

  Future<FishingSyncOwnerRow> ownerState(String owner) async {
    final row = await (db.select(
      db.fishingSyncOwners,
    )..where((r) => r.ownerId.equals(owner))).getSingleOrNull();
    if (row != null) return row;
    await db
        .into(db.fishingSyncOwners)
        .insert(
          FishingSyncOwnersCompanion.insert(
            ownerId: owner,
            deviceId: const Uuid().v4(),
          ),
          mode: InsertMode.insertOrIgnore,
        );
    return await (db.select(
      db.fishingSyncOwners,
    )..where((r) => r.ownerId.equals(owner))).getSingle();
  }

  Future<void> bootstrap(String owner) => db.transaction(() async {
    await ownerState(owner);
    final sessions = await (db.select(
      db.fishingSessions,
    )..where((r) => r.ownerId.equals(owner))).get();
    for (final row in sessions) {
      if (await read(owner, fishingSessionEntity, row.id) == null) {
        await session(owner, row.id);
      }
    }
    final events = await (db.select(
      db.fishingEvents,
    )..where((r) => r.ownerId.equals(owner))).get();
    for (final row in events) {
      if (await read(owner, fishingEventEntity, row.id) == null) {
        await event(owner, row.id);
      }
    }
    final photos = await (db.select(
      db.fishingPlacePhotos,
    )..where((r) => r.ownerId.equals(owner))).get();
    for (final row in photos) {
      if (await read(owner, fishingPlacePhotoEntity, row.id) == null) {
        await photo(owner, row.id);
      }
    }
  });

  Future<bool> hasBaseline() async {
    final owner = await accountOwner();
    return owner == null || (await ownerState(owner)).baselineLoaded;
  }

  Future<void> pullCompleted() async {
    final owner = await accountOwner();
    if (owner == null) return;
    await (db.update(db.fishingSyncOwners)
          ..where((r) => r.ownerId.equals(owner)))
        .write(const FishingSyncOwnersCompanion(baselineLoaded: Value(true)));
  }

  Future<void> stageRemote(String owner, SyncChange change) async {
    final data = change.data;
    if (change.version < 1) {
      throw const FormatException('Invalid fishing server version.');
    }
    if (data == null) {
      throw const FormatException(
        'Fishing sync requires an explicit tombstone.',
      );
    }
    final canonical = validateFishingWire(
      owner,
      change.entity,
      change.id,
      data,
    );
    final old =
        await (db.select(db.fishingSyncInbox)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.entity.equals(change.entity) &
                  r.recordId.equals(change.id),
            ))
            .getSingleOrNull();
    if (old != null && old.serverVersion >= change.version) return;
    await db
        .into(db.fishingSyncInbox)
        .insertOnConflictUpdate(
          FishingSyncInboxCompanion.insert(
            ownerId: owner,
            entity: change.entity,
            recordId: change.id,
            serverVersion: change.version,
            payload: jsonEncode(canonical),
          ),
        );
  }

  Future<void> transfer(String owner) async {
    await bootstrap(owner);
    for (final row in await (db.select(
      db.fishingSessions,
    )..where((r) => r.ownerId.equals(owner))).get()) {
      await session(owner, row.id);
    }
    // Guest provenance is rewritten by the existing atomic transfer, so build
    // the journal from the adopted rows instead of copying guest envelopes.
    await (db.delete(
      db.fishingSyncRecords,
    )..where((r) => r.ownerId.equals('guest'))).go();
    await (db.delete(
      db.fishingSyncInbox,
    )..where((r) => r.ownerId.equals('guest'))).go();
    await (db.delete(
      db.fishingSyncOwners,
    )..where((r) => r.ownerId.equals('guest'))).go();
  }
}
