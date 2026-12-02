import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:uuid/uuid.dart';

class TackleSyncHandler implements SyncEntityHandler, SyncPushPrerequisite {
  const new(this._db, {this.photosReady});
  final Future<bool> Function(String owner, List<String> ids)? photosReady;
  @override
  Future<bool> canPush(OutboxData operation) async {
    final owner = await _accountId();
    if (owner == null || !await _operationExists(operation)) return false;
    final data = outboxData(operation);
    if (data['deleted'] == true) return true;
    final row =
        await (_db.select(_db.tackleItems)..where(
              (row) =>
                  row.ownerId.equals(owner) & row.id.equals(operation.recordId),
            ))
            .getSingleOrNull();
    if (row == null) return false;
    final item = TackleItem.fromJson(
      jsonDecode(row.payload) as Map<String, Object?>,
    );
    if (item.photoIds.isEmpty) return true;
    return await photosReady?.call(owner, item.photoIds) ?? false;
  }

  final AppDatabase _db;
  @override
  String get entity => tackleEntity;

  @override
  Future<void> applyRemote(SyncChange change) => _db.transaction(() async {
    final owner = await _accountId();
    if (owner == null) {
      return;
    }
    if (!change.deleted && change.data == null) {
      throw const FormatException('Invalid tackle sync record.');
    }
    await _store(
      owner,
      change.id,
      change.version,
      change.deleted ? null : change.data,
    );
  });

  @override
  Future<void> onApplied(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) => _db.transaction(() async {
    final owner = await _accountId();
    if (owner == null) {
      return;
    }
    if (!await _operationExists(op)) {
      return;
    }
    final newer = await _otherOps(op);
    if (newer.isNotEmpty) {
      await _version(owner, op.recordId, version);
      return;
    }
    await _store(owner, op.recordId, version, record);
  });

  @override
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) => _db.transaction(() async {
    final owner = await _accountId();
    if (owner == null) {
      return null;
    }
    if (!await _operationExists(op)) {
      return null;
    }
    var local = outboxData(op);
    final newer = await _otherOps(op);
    if (newer.isNotEmpty) {
      for (final pending in newer) {
        local = _merge(local, outboxData(pending));
        await (_db.update(
          _db.outbox,
        )..where((row) => row.id.equals(pending.id))).write(
          OutboxCompanion(
            data: Value(jsonEncode(local)),
            baseVersion: Value(version),
          ),
        );
      }
      await _version(owner, op.recordId, version);
      return null;
    }
    await _store(owner, op.recordId, version, _merge(record, local));
    return local;
  });

  Future<bool> _operationExists(OutboxData op) async =>
      await (_db.select(_db.outbox)
            ..where((row) => row.id.equals(op.id) & row.opId.equals(op.opId)))
          .getSingleOrNull() !=
      null;

  Future<List<OutboxData>> _otherOps(OutboxData op) =>
      (_db.select(_db.outbox)
            ..where(
              (row) =>
                  row.entity.equals(entity) &
                  row.recordId.equals(op.recordId) &
                  row.id.isNotValue(op.id) &
                  row.status.isInValues([
                    OutboxStatus.pending,
                    OutboxStatus.processing,
                    OutboxStatus.retry,
                  ]),
            )
            ..orderBy([(row) => OrderingTerm.asc(row.id)]))
          .get();

  Future<void> _version(String owner, String id, int version) =>
      (_db.update(_db.tackleItems)
            ..where((row) => row.ownerId.equals(owner) & row.id.equals(id)))
          .write(TackleItemsCompanion(version: Value(version)));

  Future<void> _store(
    String owner,
    String id,
    int version,
    Map<String, Object?>? record,
  ) async {
    if (record == null || record['deleted'] == true) {
      if (record != null) {
        await applyTacklePhotoDeletionOutcome(_db, owner, id, version, record);
      }
      await (_db.delete(
        _db.tackleItems,
      )..where((row) => row.ownerId.equals(owner) & row.id.equals(id))).go();
      return;
    }
    if (record['id'] != null && record['id'] != id) {
      throw const FormatException('Invalid tackle response identity.');
    }
    final draft = TackleItem(id: id, ownerId: owner, data: record);
    await _db
        .into(_db.tackleItems)
        .insertOnConflictUpdate(
          TackleItemsCompanion.insert(
            ownerId: owner,
            id: id,
            payload: jsonEncode(draft.toJson()),
            version: Value(version),
            updatedAt: draft.updatedAt,
          ),
        );
  }

  Future<String?> _accountId() async {
    final account = await (_db.select(
      _db.syncState,
    )..where((row) => row.key.equals('account'))).getSingleOrNull();
    if (account == null) return null;
    return (jsonDecode(account.value) as Map<String, Object?>)['id'] as String?;
  }

  static Map<String, Object?> _merge(
    Map<String, Object?> older,
    Map<String, Object?> newer,
  ) {
    if (newer['deleted'] == true) return {...newer};
    final merged = mergeChanges(older, newer);
    if (newer.isNotEmpty) merged.remove('deleted');
    return merged;
  }
}

/// Reconciles durable local photo work with an authoritative gear tombstone.
/// Callers guard the active session; this transaction also verifies DB owner.
Future<void> applyTacklePhotoDeletionOutcome(
  AppDatabase db,
  String owner,
  String tackleId,
  int version,
  Map<String, Object?> record,
) => db.transaction(() async {
  final account = await (db.select(
    db.syncState,
  )..where((row) => row.key.equals('account'))).getSingleOrNull();
  if (account == null ||
      (jsonDecode(account.value) as Map<String, Object?>)['id'] != owner) {
    throw const FormatException('Tackle deletion context changed.');
  }
  if (record['deleted'] != true || version < 1) {
    throw const FormatException('Invalid tackle deletion outcome.');
  }
  Set<String> ids(String key) {
    final values = record[key];
    if (values == null) return {};
    if (values is! List<Object?> || values.any((value) => value is! String)) {
      throw const FormatException('Invalid photo deletion outcome.');
    }
    return values.cast<String>().toSet();
  }

  final deleted = ids('deleted_photo_ids');
  final retained = ids('retained_photo_ids');
  final reportedPending = ids('pending_photo_ids');
  if (deleted.intersection(retained).isNotEmpty ||
      deleted.intersection(reportedPending).isNotEmpty ||
      retained.intersection(reportedPending).isNotEmpty) {
    throw const FormatException('Conflicting photo deletion outcome.');
  }
  final intents =
      await (db.select(db.tackleMediaIntents)..where(
            (row) =>
                row.ownerId.equals(owner) &
                row.tackleId.equals(tackleId) &
                row.action.equals('delete') &
                row.state.isNotValue('ready'),
          ))
          .get();
  for (final intent in intents) {
    final payload = jsonDecode(intent.payload) as Map<String, Object?>;
    final priorVersion = payload['base_version'];
    if (priorVersion is int && priorVersion > version) continue;
    final candidates = (jsonDecode(intent.photoIds) as List).cast<String>();
    final ready = candidates.where(deleted.contains).toList();
    final pending = candidates
        .where((id) => !deleted.contains(id) && !retained.contains(id))
        .toList();
    final nextPayload = jsonEncode({'base_version': version});
    if (ready.isNotEmpty && pending.isNotEmpty) {
      await db
          .into(db.tackleMediaIntents)
          .insert(
            TackleMediaIntentsCompanion.insert(
              id: const Uuid().v4(),
              ownerId: owner,
              tackleId: tackleId,
              action: 'delete',
              photoIds: jsonEncode(ready),
              payload: nextPayload,
              state: 'ready',
              createdAt: intent.createdAt,
            ),
          );
    }
    await (db.update(
      db.tackleMediaIntents,
    )..where((row) => row.id.equals(intent.id))).write(
      TackleMediaIntentsCompanion(
        state: Value(pending.isEmpty ? 'ready' : 'awaiting_media'),
        photoIds: Value(jsonEncode(pending.isEmpty ? ready : pending)),
        payload: Value(nextPayload),
      ),
    );
  }
});
