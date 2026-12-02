import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/trips/data/trip_wire.dart';

class TripSyncHandler implements SyncEntityHandler {
  const new(this._db);
  final AppDatabase _db;
  @override
  String get entity => tripEntity;

  @override
  Future<void> applyRemote(SyncChange change) => _db.transaction(() async {
    final owner = await _accountId();
    if (owner == null) {
      return;
    }
    if (!change.deleted && change.data == null) {
      throw const FormatException('Invalid trip sync record.');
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
      (_db.update(_db.tripDrafts)
            ..where((row) => row.ownerId.equals(owner) & row.id.equals(id)))
          .write(TripDraftsCompanion(version: Value(version)));

  Future<void> _store(
    String owner,
    String id,
    int version,
    Map<String, Object?>? record,
  ) async {
    if (record == null || record['deleted'] == true) {
      await (_db.delete(_db.tripFactSnapshots)
            ..where((row) => row.ownerId.equals(owner) & row.tripId.equals(id)))
          .go();
      await (_db.delete(
        _db.tripDrafts,
      )..where((row) => row.ownerId.equals(owner) & row.id.equals(id))).go();
      return;
    }
    final draft = tripFromWire(id, owner, record);
    await _db
        .into(_db.tripDrafts)
        .insertOnConflictUpdate(
          TripDraftsCompanion.insert(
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
    if (newer['deleted'] == true) return {'deleted': true};
    final merged = mergeChanges(older, newer);
    if (newer.isNotEmpty) merged.remove('deleted');
    return merged;
  }
}
