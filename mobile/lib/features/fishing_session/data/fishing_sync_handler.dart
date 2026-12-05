import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_store.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_wire.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:uuid/uuid.dart';

/// The same owner journal is used by foreground and WorkManager engines.
class FishingSyncHandler
    implements
        SyncEntityHandler,
        SyncPushPrerequisite,
        SyncPreparation,
        SyncPullObserver,
        SyncUnsentPullObserver,
        SyncRejectionObserver {
  const new(this.db, this.entity, {this.readyPhotos, this.unavailablePhotos});
  final AppDatabase db;
  @override
  final String entity;
  final Future<Set<String>> Function(String owner, Set<String> ids)?
  readyPhotos;
  final Future<Set<String>> Function(String owner, Set<String> ids)?
  unavailablePhotos;
  FishingSyncStore get store => FishingSyncStore(db);

  @override
  Future<bool> observesUnsentPull(SyncChange change) async {
    if (entity != fishingSessionEntity) return false;
    if (change.deleted) return true;
    final owner = await store.accountOwner();
    if (owner == null) return false;
    final local = await store.read(owner, entity, change.id);
    return local != null &&
        fishingObject(
              fishingObject(jsonDecode(local.payload))['session'],
            )['ended_at'] !=
            null &&
        change.data?['session'] is Map<String, Object?> &&
        fishingObject(change.data!['session'])['ended_at'] != null;
  }

  @override
  Future<void> onRejected(OutboxData operation, String code) =>
      db.transaction(() async {
        final owner = await store.accountOwner();
        if (owner == null) return;
        final row = await store.read(owner, entity, operation.recordId);
        if (row == null || row.opId != operation.opId) return;
        final history = jsonDecode(row.failureHistory) as List<Object?>;
        if (history.any(
          (entry) =>
              entry is Map &&
              entry['op_id'] == operation.opId &&
              entry['code'] == code,
        )) {
          return;
        }
        history.add({
          'op_id': operation.opId,
          'data': jsonDecode(operation.data),
          'code': code,
        });
        await (db.update(db.fishingSyncRecords)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.entity.equals(entity) &
                  r.recordId.equals(row.recordId),
            ))
            .write(
              FishingSyncRecordsCompanion(
                failureHistory: Value(jsonEncode(history)),
              ),
            );
      });

  @override
  Future<void> preparePush() => db.transaction(() async {
    final owner = await store.accountOwner();
    if (owner == null) return;
    await store.bootstrap(owner);
    if (entity == fishingSessionEntity) {
      final pending =
          await (db.select(db.fishingSyncRecords)..where(
                (r) =>
                    r.ownerId.equals(owner) &
                    r.entity.equals(entity) &
                    r.conflict.isNotNull(),
              ))
              .get();
      for (final row in pending) {
        final conflict = fishingObject(jsonDecode(row.conflict!));
        if (conflict['active_conflict'] != true &&
            conflict['remote'] != null &&
            conflict['server_version'] is int) {
          await acceptFirstFishingCompletion(
            db,
            row,
            conflict['server_version']! as int,
            validateFishingWire(
              owner,
              entity,
              row.recordId,
              fishingObject(conflict['remote']),
            ),
          );
        }
      }
    }

    if (entity == fishingEventEntity && readyPhotos != null) {
      final events =
          await (db.select(db.fishingSyncRecords)..where(
                (r) =>
                    r.ownerId.equals(owner) &
                    r.entity.equals(entity) &
                    r.conflict.isNull(),
              ))
              .get();
      for (final event in events) {
        final data = fishingObject(jsonDecode(event.payload));
        final detail = data['catch_details'];
        if (detail is! Map<String, Object?>) continue;
        final wanted = (fishingObject(detail['input'])['photo_ids']! as List)
            .cast<String>()
            .toSet();
        for (final binding in detail['photo_bindings']! as List) {
          wanted.add(fishingObject(binding)['media_id']! as String);
        }
        final unavailable =
            await unavailablePhotos?.call(owner, wanted) ?? <String>{};
        final ready = {
          ...(data['photo_ids']! as List).cast<String>().where(
            (id) => wanted.contains(id) && !unavailable.contains(id),
          ),
          ...await readyPhotos!(owner, wanted),
        }.toList()..sort();
        if (!fishingJsonEqual(data['photo_ids'], ready)) {
          data['photo_ids'] = ready;
          await store.record(owner, entity, event.recordId, data);
        }
      }
    }
    final rows =
        await (db.select(db.fishingSyncRecords)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.entity.equals(entity) &
                  r.dirty.equals(true) &
                  r.conflict.isNull(),
            ))
            .get();
    for (final original in rows) {
      var row = original;
      final oldOp = row.opId == null
          ? null
          : await (db.select(
              db.outbox,
            )..where((r) => r.opId.equals(row.opId!))).getSingleOrNull();
      if (oldOp != null) {
        if (oldOp.status != OutboxStatus.failed ||
            fishingJsonEqual(jsonDecode(oldOp.data), jsonDecode(row.payload))) {
          continue;
        }
        final failures = jsonDecode(row.failureHistory) as List<Object?>;
        if (!failures.any(
          (entry) =>
              entry is Map &&
              entry['op_id'] == oldOp.opId &&
              entry['code'] == oldOp.lastError,
        )) {
          failures.add({
            'op_id': oldOp.opId,
            'data': jsonDecode(oldOp.data),
            'code': oldOp.lastError,
          });
        }
        await (db.update(db.fishingSyncRecords)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.entity.equals(entity) &
                  r.recordId.equals(row.recordId),
            ))
            .write(
              FishingSyncRecordsCompanion(
                failureHistory: Value(jsonEncode(failures)),
                opId: const Value(null),
                sentPayload: const Value(null),
              ),
            );
        await (db.delete(
          db.outbox,
        )..where((r) => r.opId.equals(oldOp.opId))).go();
        row = (await store.read(owner, entity, row.recordId))!;
      }
      final data = row.sentPayload == null
          ? fishingObject(jsonDecode(row.payload))
          : fishingObject(jsonDecode(row.sentPayload!));
      if (row.sentPayload == null) {
        final photoIds = <String>{};
        if (entity == fishingEventEntity && data['catch_details'] != null) {
          final detail = fishingObject(data['catch_details']);
          photoIds.addAll(
            (fishingObject(detail['input'])['photo_ids']! as List)
                .cast<String>(),
          );
          for (final binding in detail['photo_bindings']! as List) {
            photoIds.add(fishingObject(binding)['media_id']! as String);
          }
        } else if (entity == fishingPlacePhotoEntity) {
          photoIds.add(fishingObject(data['photo'])['media_id']! as String);
        }
        final ready = photoIds.isEmpty
            ? <String>{}
            : await readyPhotos?.call(owner, photoIds) ?? <String>{};
        if (entity == fishingEventEntity) {
          data['photo_ids'] = {
            ...(data['photo_ids']! as List).cast<String>().where(
              photoIds.contains,
            ),
            ...ready,
          }.toList()..sort();
        }
        if (entity == fishingPlacePhotoEntity) {
          final photo = fishingObject(data['photo']);
          if (photo['deleted'] != true && !ready.contains(photo['media_id'])) {
            continue;
          }
          data['media_id'] = photo['deleted'] == true
              ? null
              : photo['media_id'];
        }
      }
      final id = row.opId ?? const Uuid().v4();
      await db
          .into(db.outbox)
          .insert(
            OutboxCompanion.insert(
              opId: id,
              entity: entity,
              recordId: row.recordId,
              action: 'upsert',
              baseVersion: Value(row.serverVersion),
              data: jsonEncode(data),
              status: OutboxStatus.pending,
              createdAt: row.updatedAt,
              updatedAt: row.updatedAt,
            ),
          );
      await (db.update(db.fishingSyncRecords)..where(
            (r) =>
                r.ownerId.equals(owner) &
                r.entity.equals(entity) &
                r.recordId.equals(row.recordId),
          ))
          .write(
            FishingSyncRecordsCompanion(
              opId: Value(id),
              sentPayload: Value(jsonEncode(data)),
            ),
          );
    }
  });

  @override
  Future<bool> canPush(OutboxData operation) async {
    final owner = await store.accountOwner();
    if (owner == null) return false;
    final row = await store.read(owner, entity, operation.recordId);
    if (row == null || row.opId != operation.opId || row.conflict != null) {
      return false;
    }
    final data = fishingObject(jsonDecode(operation.data));
    if (entity == fishingSessionEntity) return true;
    final child = fishingObject(
      data[entity == fishingEventEntity ? 'event' : 'photo'],
    );
    final parent = await store.read(
      owner,
      fishingSessionEntity,
      child['session_id']! as String,
    );
    if (parent?.serverVersion == null ||
        parent?.conflict != null ||
        fishingObject(jsonDecode(parent!.payload))['deleted'] == true) {
      return false;
    }
    final locationId = entity == fishingEventEntity
        ? child['location_event_id']
        : null;
    if (locationId is String && locationId != operation.recordId) {
      final source = await store.read(owner, fishingEventEntity, locationId);
      if (source?.serverVersion == null || source?.conflict != null) {
        return false;
      }
    }
    return true;
  }

  @override
  Future<void> applyRemote(SyncChange change) => db.transaction(() async {
    final owner = await store.accountOwner();
    if (owner == null) return;
    final local = await store.read(owner, entity, change.id);
    if (local != null &&
        local.serverVersion != null &&
        local.serverVersion! >= change.version) {
      return;
    }
    await store.stageRemote(owner, change);
    await drainFishingInbox(db, owner);
  });

  @override
  Future<void> onApplied(
    OutboxData op,
    int version,
    Map<String, Object?> rawRecord,
  ) => db.transaction(() async {
    final owner = await store.accountOwner();
    if (owner == null) return;
    final row = await store.read(owner, entity, op.recordId);
    if (row == null || row.opId != op.opId) return;
    if (version < 1) {
      throw const FormatException('Invalid fishing server version.');
    }
    final record = validateFishingWire(owner, entity, op.recordId, rawRecord);
    if (await acceptFishingSessionDeletion(db, row, version, record)) return;
    if (await acceptFirstFishingCompletion(db, row, version, record)) return;
    final submitted = fishingObject(jsonDecode(row.sentPayload!));
    final local = fishingObject(jsonDecode(row.payload));
    // Attachment readiness is transport metadata, not a new user edit.
    submitted
      ..remove('photo_ids')
      ..remove('media_id');
    final comparable = {...local}
      ..remove('photo_ids')
      ..remove('media_id');
    final changed = !fishingJsonEqual(submitted, comparable);
    if (!changed) {
      await installFishingWire(
        db,
        owner,
        entity,
        op.recordId,
        record,
        serverVersion: version,
      );
    }
    final installed = changed
        ? local
        : await installedFishingWire(db, owner, entity, op.recordId, record);
    await (db.update(db.fishingSyncRecords)..where(
          (r) =>
              r.ownerId.equals(owner) &
              r.entity.equals(entity) &
              r.recordId.equals(op.recordId),
        ))
        .write(
          FishingSyncRecordsCompanion(
            payload: Value(jsonEncode(installed)),
            baseline: Value(jsonEncode(record)),
            serverVersion: Value(version),
            dirty: Value(changed),
            opId: const Value(null),
            sentPayload: const Value(null),
          ),
        );
    await drainFishingInbox(db, owner);
  });

  @override
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> rawRecord,
  ) => db.transaction(() async {
    final owner = await store.accountOwner();
    if (owner == null) return null;
    final row = await store.read(owner, entity, op.recordId);
    if (row == null || row.opId != op.opId) return null;
    final record = rawRecord['active_conflict'] == true
        ? rawRecord
        : validateFishingWire(owner, entity, op.recordId, rawRecord);
    if (record['active_conflict'] == true) {
      if (entity != fishingSessionEntity) {
        throw const FormatException('Invalid active conflict entity.');
      }
      final active = fishingObject(record['active']);
      final activeId = active['id'];
      if (activeId is! String ||
          activeId == op.recordId ||
          active['version'] is! int ||
          (active['version']! as int) < 1) {
        throw const FormatException('Invalid active fishing conflict.');
      }
      final activeWire = validateFishingWire(
        owner,
        fishingSessionEntity,
        activeId,
        active,
      );
      if (fishingObject(activeWire['session'])['ended_at'] != null) {
        throw const FormatException(
          'An active fishing conflict must be active.',
        );
      }
      final localSession = fishingObject(
        fishingObject(jsonDecode(row.payload))['session'],
      );
      if (localSession['ended_at'] != null) {
        final failures = (jsonDecode(row.failureHistory) as List<Object?>)
          ..add({'choice': record, 'code': 'local_session_completed'});
        await (db.update(db.fishingSyncRecords)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.entity.equals(entity) &
                  r.recordId.equals(op.recordId),
            ))
            .write(
              FishingSyncRecordsCompanion(
                conflict: const Value(null),
                opId: const Value(null),
                sentPayload: const Value(null),
                dirty: const Value(true),
                failureHistory: Value(jsonEncode(failures)),
              ),
            );
        return null;
      }
      // The other UUID must never be installed as the submitted session.
      await (db.update(db.fishingSyncRecords)..where(
            (r) =>
                r.ownerId.equals(owner) &
                r.entity.equals(entity) &
                r.recordId.equals(op.recordId),
          ))
          .write(
            FishingSyncRecordsCompanion(
              conflict: Value(jsonEncode(record)),
              opId: const Value(null),
              sentPayload: const Value(null),
            ),
          );
      return null;
    }
    if (version < 1) {
      throw const FormatException('Invalid fishing server version.');
    }
    final local = fishingObject(jsonDecode(row.payload));
    if (await acceptFishingSessionDeletion(db, row, version, record)) {
      return null;
    }
    if (entity == fishingSessionEntity && local['deleted'] == true) {
      final tombstone = {...record, 'deleted': true};
      await _resolved(
        owner,
        row,
        version,
        tombstone,
        baseline: record,
        dirty: true,
      );
      return null;
    }
    if (await acceptFirstFishingCompletion(db, row, version, record)) {
      return null;
    }
    final merged = entity == fishingEventEntity && row.baseline != null
        ? mergeFishingCatch(
            fishingObject(jsonDecode(row.baseline!)),
            local,
            record,
          )
        : (value: null, conflicts: <String>{'record'});
    if (fishingJsonEqual(local, record)) {
      await installFishingWire(db, owner, entity, op.recordId, record);
      await _resolved(owner, row, version, record, dirty: false);
    } else if (merged.value != null) {
      await installFishingWire(db, owner, entity, op.recordId, merged.value!);
      await _resolved(
        owner,
        row,
        version,
        merged.value!,
        baseline: record,
        dirty: true,
      );
    } else {
      await (db.update(db.fishingSyncRecords)..where(
            (r) =>
                r.ownerId.equals(owner) &
                r.entity.equals(entity) &
                r.recordId.equals(op.recordId),
          ))
          .write(
            FishingSyncRecordsCompanion(
              conflict: Value(
                jsonEncode({
                  'baseline': row.baseline == null
                      ? null
                      : jsonDecode(row.baseline!),
                  'local': local,
                  'remote': record,
                  'server_version': version,
                  'fields': merged.conflicts.toList(),
                }),
              ),
              opId: const Value(null),
              sentPayload: const Value(null),
            ),
          );
    }
    return null;
  });

  Future<void> _resolved(
    String owner,
    FishingSyncRecordRow row,
    int version,
    Map<String, Object?> data, {
    required bool dirty,
    Map<String, Object?>? baseline,
  }) async {
    final installed = await installedFishingWire(
      db,
      owner,
      entity,
      row.recordId,
      data,
    );
    await (db.update(db.fishingSyncRecords)..where(
          (r) =>
              r.ownerId.equals(owner) &
              r.entity.equals(entity) &
              r.recordId.equals(row.recordId),
        ))
        .write(
          FishingSyncRecordsCompanion(
            payload: Value(jsonEncode(installed)),
            baseline: Value(jsonEncode(baseline ?? data)),
            serverVersion: Value(version),
            dirty: Value(dirty),
            conflict: const Value(null),
            opId: const Value(null),
            sentPayload: const Value(null),
          ),
        );
  }

  @override
  Future<void> pullCompleted() async {
    await store.pullCompleted();
    final owner = await store.accountOwner();
    if (owner != null) await drainFishingInbox(db, owner);
  }
}

/// Only completion differs: an immutable identity collision stays unresolved.
bool sameFishingCompletionHistory(
  Map<String, Object?> left,
  Map<String, Object?> right,
) {
  Map<String, Object?> history(Map<String, Object?> wire) {
    final session = fishingObject(jsonDecode(jsonEncode(wire['session'])))
      ..remove('version')
      ..remove('ended_at');
    session['started_at'] = DateTime.parse(session['started_at']! as String)
        .toUtc()
        .toIso8601String();
    fishingObject(session['input']).putIfAbsent('place_context', () => null);
    final snapshot = fishingObject(session['initial_snapshot']);
    snapshot['captured_at'] = DateTime.parse(snapshot['captured_at']! as String)
        .toUtc()
        .toIso8601String();
    for (final raw in fishingObject(snapshot['sections']).values) {
      final section = fishingObject(raw);
      if (section['cached_at'] != null) {
        section['cached_at'] = DateTime.parse(section['cached_at']! as String)
            .toUtc()
            .toIso8601String();
      }
    }
    return session;
  }

  return fishingJsonEqual(history(left), history(right));
}

/// Retain the entire alternative before replacing the canonical time/receipt.
Future<bool> acceptFirstFishingCompletion(
  AppDatabase db,
  FishingSyncRecordRow row,
  int version,
  Map<String, Object?> remote,
) => db.transaction(() async {
  if (row.entity != fishingSessionEntity ||
      remote['deleted'] == true ||
      fishingObject(jsonDecode(row.payload))['deleted'] == true ||
      version < 1 ||
      (row.serverVersion != null && row.serverVersion! >= version)) {
    return false;
  }
  final local = fishingObject(jsonDecode(row.payload));
  if (fishingObject(local['session'])['ended_at'] == null ||
      fishingObject(remote['session'])['ended_at'] == null ||
      !sameFishingCompletionHistory(local, remote)) {
    return false;
  }
  final receipt =
      await (db.select(db.fishingCompletionEvidence)..where(
            (r) =>
                r.ownerId.equals(row.ownerId) &
                r.sessionId.equals(row.recordId),
          ))
          .getSingleOrNull();
  if (DateTime.parse(fishingObject(local['session'])['ended_at']! as String) ==
          DateTime.parse(
            fishingObject(remote['session'])['ended_at']! as String,
          ) &&
      fishingJsonEqual(
        local['completion_evidence'],
        remote['completion_evidence'],
      ) &&
      fishingJsonEqual(
        receipt == null ? null : jsonDecode(receipt.payload),
        remote['completion_evidence'],
      )) {
    return false;
  }
  final history = (jsonDecode(row.failureHistory) as List<Object?>)
    ..add({
      'code': 'first_server_completion',
      'local': local,
      'remote': remote,
      'baseline': row.baseline == null ? null : jsonDecode(row.baseline!),
      'completion_evidence': receipt == null
          ? null
          : jsonDecode(receipt.payload),
      'previous_conflict': row.conflict == null
          ? null
          : jsonDecode(row.conflict!),
      'sent_payload': row.sentPayload == null
          ? null
          : jsonDecode(row.sentPayload!),
      'op_id': row.opId,
      'server_version': version,
    });
  await installFishingWire(
    db,
    row.ownerId,
    row.entity,
    row.recordId,
    remote,
    serverVersion: version,
  );
  final installed = await installedFishingWire(
    db,
    row.ownerId,
    row.entity,
    row.recordId,
    remote,
  );
  await (db.update(db.fishingSyncRecords)..where(
        (r) =>
            r.ownerId.equals(row.ownerId) &
            r.entity.equals(row.entity) &
            r.recordId.equals(row.recordId),
      ))
      .write(
        FishingSyncRecordsCompanion(
          payload: Value(jsonEncode(installed)),
          baseline: Value(jsonEncode(remote)),
          serverVersion: Value(version),
          dirty: const Value(false),
          conflict: const Value(null),
          opId: const Value(null),
          sentPayload: const Value(null),
          failureHistory: Value(jsonEncode(history)),
        ),
      );
  if (row.opId != null) {
    await (db.delete(db.outbox)..where((r) => r.opId.equals(row.opId!))).go();
  }
  await (db.delete(db.fishingSyncInbox)..where(
        (r) =>
            r.ownerId.equals(row.ownerId) &
            r.entity.equals(row.entity) &
            r.recordId.equals(row.recordId) &
            r.serverVersion.isSmallerOrEqualValue(version),
      ))
      .go();
  return true;
});

/// Retain competing local edits before hiding a server-deleted session.
Future<bool> acceptFishingSessionDeletion(
  AppDatabase db,
  FishingSyncRecordRow row,
  int version,
  Map<String, Object?> remote,
) async {
  if (row.entity != fishingSessionEntity ||
      remote['deleted'] != true ||
      (row.serverVersion != null && row.serverVersion! >= version)) {
    return false;
  }
  final history = (jsonDecode(row.failureHistory) as List<Object?>)
    ..add({
      'code': 'session_deleted',
      'local': jsonDecode(row.payload),
      'remote': remote,
    });
  await installFishingWire(db, row.ownerId, row.entity, row.recordId, remote);
  await (db.update(db.fishingSyncRecords)..where(
        (r) =>
            r.ownerId.equals(row.ownerId) &
            r.entity.equals(row.entity) &
            r.recordId.equals(row.recordId),
      ))
      .write(
        FishingSyncRecordsCompanion(
          payload: Value(
            jsonEncode({
              ...fishingObject(jsonDecode(row.payload)),
              'deleted': true,
            }),
          ),
          baseline: Value(jsonEncode(remote)),
          serverVersion: Value(version),
          dirty: const Value(false),
          conflict: const Value(null),
          opId: const Value(null),
          sentPayload: const Value(null),
          failureHistory: Value(jsonEncode(history)),
        ),
      );
  if (row.opId != null) {
    await (db.delete(db.outbox)..where((r) => r.opId.equals(row.opId!))).go();
  }
  await (db.delete(db.fishingSyncInbox)..where(
        (r) =>
            r.ownerId.equals(row.ownerId) &
            r.entity.equals(row.entity) &
            r.recordId.equals(row.recordId),
      ))
      .go();
  return true;
}

Future<void> drainFishingInbox(AppDatabase db, String owner) async {
  final store = FishingSyncStore(db);
  var progress = true;
  while (progress) {
    progress = false;
    final rows = await (db.select(
      db.fishingSyncInbox,
    )..where((r) => r.ownerId.equals(owner))).get();
    for (final row in rows) {
      final data = fishingObject(jsonDecode(row.payload));
      final local = await store.read(owner, row.entity, row.recordId);
      if (local != null &&
          await acceptFishingSessionDeletion(
            db,
            local,
            row.serverVersion,
            data,
          )) {
        progress = true;
        continue;
      }
      if (local != null &&
          await acceptFirstFishingCompletion(
            db,
            local,
            row.serverVersion,
            data,
          )) {
        progress = true;
        continue;
      }
      if (local?.dirty == true || local?.conflict != null) continue;
      if (local?.serverVersion != null &&
          local!.serverVersion! >= row.serverVersion) {
        await (db.delete(db.fishingSyncInbox)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.entity.equals(row.entity) &
                  r.recordId.equals(row.recordId),
            ))
            .go();
        progress = true;
        continue;
      }
      if (!await installFishingWire(
        db,
        owner,
        row.entity,
        row.recordId,
        data,
        serverVersion: row.serverVersion,
      )) {
        continue;
      }
      final installed = await installedFishingWire(
        db,
        owner,
        row.entity,
        row.recordId,
        data,
      );
      await db
          .into(db.fishingSyncRecords)
          .insertOnConflictUpdate(
            FishingSyncRecordsCompanion.insert(
              ownerId: owner,
              entity: row.entity,
              recordId: row.recordId,
              payload: jsonEncode(installed),
              baseline: Value(row.payload),
              serverVersion: Value(row.serverVersion),
              dirty: const Value(false),
              updatedAt: DateTime.now().toUtc(),
            ),
          );
      await (db.delete(db.fishingSyncInbox)..where(
            (r) =>
                r.ownerId.equals(owner) &
                r.entity.equals(row.entity) &
                r.recordId.equals(row.recordId),
          ))
          .go();
      progress = true;
    }
  }
}

/// Installs only database records. It never overwrites local media files.
Future<bool> installFishingWire(
  AppDatabase db,
  String owner,
  String entity,
  String id,
  Map<String, Object?> raw, {
  int? serverVersion,
}) async {
  final data = validateFishingWire(owner, entity, id, raw);
  if (entity == fishingSessionEntity) {
    if (data['deleted'] == true) {
      final value = FishingSession.fromJson(fishingObject(data['session']));
      await db
          .into(db.fishingSessions)
          .insert(
            FishingSessionsCompanion.insert(
              ownerId: owner,
              id: id,
              status: 'deleted',
              payload: jsonEncode(value.toJson()),
              version: value.version,
              startedAt: value.startedAt,
              endedAt: Value(value.endedAt),
            ),
            mode: InsertMode.insertOrIgnore,
          );
      await (db.update(db.fishingSessions)
            ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
          .write(const FishingSessionsCompanion(status: Value('deleted')));
      return true;
    }
    final retained =
        await (db.select(db.fishingSessions)
              ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
            .getSingleOrNull();
    if (retained?.status == 'deleted') return true;
    final value = fishingObject(data['session']);
    final previous =
        await (db.select(db.fishingSessions)
              ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
            .getSingleOrNull();
    bumpFishingLocalRevision(value, previous?.payload);
    final active =
        await (db.select(db.fishingSessions)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.status.equals('active') &
                  r.id.isNotValue(id),
            ))
            .getSingleOrNull();
    if (value['ended_at'] == null && active != null) {
      final store = FishingSyncStore(db);
      await store.session(owner, active.id);
      await (db.update(db.fishingSyncRecords)..where(
            (r) =>
                r.ownerId.equals(owner) &
                r.entity.equals(fishingSessionEntity) &
                r.recordId.equals(active.id),
          ))
          .write(
            FishingSyncRecordsCompanion(
              conflict: Value(
                jsonEncode({
                  'active_conflict': true,
                  'active': {'id': id, 'version': serverVersion, ...data},
                }),
              ),
            ),
          );
      return false;
    }
    await db
        .into(db.fishingSessions)
        .insertOnConflictUpdate(
          FishingSessionsCompanion.insert(
            ownerId: owner,
            id: id,
            status: value['ended_at'] == null ? 'active' : 'completed',
            payload: jsonEncode(value),
            version: value['version']! as int,
            startedAt: DateTime.parse(value['started_at']! as String),
            endedAt: Value(
              value['ended_at'] == null
                  ? null
                  : DateTime.parse(value['ended_at']! as String),
            ),
          ),
        );
    final evidence = data['completion_evidence'];
    await (db.delete(
      db.fishingCompletionEvidence,
    )..where((r) => r.ownerId.equals(owner) & r.sessionId.equals(id))).go();
    if (evidence != null) {
      await db
          .into(db.fishingCompletionEvidence)
          .insertOnConflictUpdate(
            FishingCompletionEvidenceCompanion.insert(
              ownerId: owner,
              sessionId: id,
              payload: jsonEncode(evidence),
            ),
          );
    }
    return true;
  }
  final value = fishingObject(
    data[entity == fishingEventEntity ? 'event' : 'photo'],
  );
  final sessionId = value['session_id']! as String;
  final parent =
      await (db.select(db.fishingSessions)
            ..where((r) => r.ownerId.equals(owner) & r.id.equals(sessionId)))
          .getSingleOrNull();
  if (parent == null) return false;
  if (entity == fishingEventEntity) {
    final locationId = value['location_event_id'];
    if (locationId is String && locationId != id) {
      final location =
          await (db.select(db.fishingEvents)..where(
                (r) =>
                    r.ownerId.equals(owner) &
                    r.id.equals(locationId) &
                    r.sessionId.equals(sessionId) &
                    r.type.equals('point_change'),
              ))
              .getSingleOrNull();
      if (location == null) return false;
    }
    final previous =
        await (db.select(db.fishingEvents)
              ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
            .getSingleOrNull();
    bumpFishingLocalRevision(value, previous?.payload);
    await db
        .into(db.fishingEvents)
        .insertOnConflictUpdate(
          FishingEventsCompanion.insert(
            ownerId: owner,
            id: id,
            sessionId: sessionId,
            version: value['version']! as int,
            localOrdinal: value['local_ordinal']! as int,
            type: value['type']! as String,
            deleted: value['deleted']! as bool,
            occurredAt: DateTime.parse(value['occurred_at']! as String),
            payload: jsonEncode(value),
          ),
        );
    final detail = data['catch_details'];
    if (detail is Map<String, Object?>) {
      final previous =
          await (db.select(db.catchDetails)
                ..where((r) => r.ownerId.equals(owner) & r.eventId.equals(id)))
              .getSingleOrNull();
      bumpFishingLocalRevision(detail, previous?.payload);
      await db
          .into(db.catchDetails)
          .insertOnConflictUpdate(
            CatchDetailsCompanion.insert(
              ownerId: owner,
              eventId: id,
              sessionId: sessionId,
              version: detail['version']! as int,
              deleted: detail['deleted']! as bool,
              payload: jsonEncode(detail),
              createdAt: DateTime.parse(detail['created_at']! as String),
              updatedAt: DateTime.parse(detail['updated_at']! as String),
            ),
          );
      await (db.delete(
        db.catchPhotoLinks,
      )..where((r) => r.ownerId.equals(owner) & r.eventId.equals(id))).go();
      if (detail['deleted'] != true) {
        final input = fishingObject(detail['input']);
        final ids = {...(input['photo_ids']! as List).cast<String>()};
        for (final binding in detail['photo_bindings']! as List) {
          ids.add(fishingObject(binding)['media_id']! as String);
        }
        for (final mediaId in ids) {
          await db
              .into(db.catchPhotoLinks)
              .insert(
                CatchPhotoLinksCompanion.insert(
                  ownerId: owner,
                  eventId: id,
                  mediaId: mediaId,
                  scope: 'sync',
                ),
              );
        }
      }
    }
    return true;
  }
  final previous = await (db.select(
    db.fishingPlacePhotos,
  )..where((r) => r.ownerId.equals(owner) & r.id.equals(id))).getSingleOrNull();
  if (value['deleted'] == true ||
      (previous != null && previous.mediaId != value['media_id'])) {
    await (db.delete(
      db.fishingCameraPoses,
    )..where((row) => row.ownerId.equals(owner) & row.photoId.equals(id))).go();
  }
  bumpFishingLocalRevision(value, previous?.payload);
  await db
      .into(db.fishingPlacePhotos)
      .insertOnConflictUpdate(
        FishingPlacePhotosCompanion.insert(
          ownerId: owner,
          id: id,
          sessionId: sessionId,
          mediaId: value['media_id']! as String,
          version: value['version']! as int,
          deleted: value['deleted']! as bool,
          payload: jsonEncode(value),
        ),
      );
  return true;
}

/// Local form CAS must advance even when another device reused our revision.
void bumpFishingLocalRevision(Map<String, Object?> incoming, String? previous) {
  if (previous == null) return;
  final old = fishingObject(jsonDecode(previous));
  final oldVersion = old.remove('version')! as int;
  final next = {...incoming}..remove('version');
  incoming['version'] = fishingJsonEqual(old, next)
      ? oldVersion
      : (incoming['version']! as int) > oldVersion
      ? incoming['version']
      : oldVersion + 1;
}

Future<Map<String, Object?>> installedFishingWire(
  AppDatabase db,
  String owner,
  String entity,
  String id,
  Map<String, Object?> transport,
) async {
  final result = {...transport};
  if (entity == fishingSessionEntity) {
    final row = await (db.select(
      db.fishingSessions,
    )..where((r) => r.ownerId.equals(owner) & r.id.equals(id))).getSingle();
    result['session'] = jsonDecode(row.payload);
  } else if (entity == fishingEventEntity) {
    final row = await (db.select(
      db.fishingEvents,
    )..where((r) => r.ownerId.equals(owner) & r.id.equals(id))).getSingle();
    result['event'] = jsonDecode(row.payload);
    final detail =
        await (db.select(db.catchDetails)
              ..where((r) => r.ownerId.equals(owner) & r.eventId.equals(id)))
            .getSingleOrNull();
    result['catch_details'] = detail == null
        ? null
        : jsonDecode(detail.payload);
  } else {
    final row = await (db.select(
      db.fishingPlacePhotos,
    )..where((r) => r.ownerId.equals(owner) & r.id.equals(id))).getSingle();
    result['photo'] = jsonDecode(row.payload);
  }
  return result;
}
