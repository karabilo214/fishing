import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_handler.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_store.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_wire.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Real composition enables reconciliation, independently of widget scaffolds.
final fishingCloudReconciliationEnabledProvider = Provider<bool>(
  (ref) => false,
);

class FishingSyncResolution {
  const new(this.db, this.api, {required this.isCurrent});
  final AppDatabase db;
  final ApiClient api;
  final bool Function() isCurrent;
  FishingSyncStore get store => FishingSyncStore(db);

  Future<String?> _generation(String owner) async {
    if (!isCurrent()) throw const FishingResolutionCancelled();
    final account = await (db.select(
      db.syncState,
    )..where((r) => r.key.equals('account'))).getSingleOrNull();
    if (account == null ||
        fishingObject(jsonDecode(account.value))['id'] != owner) {
      throw const FishingResolutionCancelled();
    }
    final generation =
        (await (db.select(db.syncState)
                  ..where((r) => r.key.equals('session_generation')))
                .getSingleOrNull())
            ?.value;
    if (!isCurrent()) throw const FishingResolutionCancelled();
    return generation;
  }

  Future<void> _guard(String owner, String? generation) async {
    if (!isCurrent() || generation != await _generation(owner)) {
      throw const FishingResolutionCancelled();
    }
    if (await (db.select(
          db.syncState,
        )..where((r) => r.key.equals('session_ending'))).getSingleOrNull() !=
        null) {
      throw const FishingResolutionCancelled();
    }
  }

  /// Before authorisation completes; offline local sessions stay tentative.
  Future<bool> reconcileActive(String owner) async {
    final generation = await _generation(owner);
    final Map<String, dynamic> response;
    try {
      response = await api.get('/sessions/active', accountId: owner);
    } on AppFailure {
      return false;
    }
    await _guard(owner, generation);
    return await db.transaction(() async {
      await _guard(owner, generation);
      final raw = response['data'];
      if (raw == null) return false;
      final active = fishingObject(raw);
      final id = active['id']! as String;
      final version = active['version']! as int;
      final wire = validateFishingWire(owner, fishingSessionEntity, id, active);
      final local =
          await (db.select(db.fishingSessions)..where(
                (r) => r.ownerId.equals(owner) & r.status.equals('active'),
              ))
              .getSingleOrNull();
      if (local != null && local.id != id) {
        await store.session(owner, local.id);
        await (db.update(db.fishingSyncRecords)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.entity.equals(fishingSessionEntity) &
                  r.recordId.equals(local.id),
            ))
            .write(
              FishingSyncRecordsCompanion(
                conflict: Value(
                  jsonEncode({
                    'active_conflict': true,
                    'active': {'id': id, 'version': version, ...wire},
                  }),
                ),
              ),
            );
        await _guard(owner, generation);
        return true;
      }
      final existing =
          await (db.select(db.fishingSessions)
                ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
              .getSingleOrNull();
      final journal = await store.read(owner, fishingSessionEntity, id);
      if (existing != null &&
          (journal?.dirty == true || existing.status == 'completed')) {
        return false;
      }
      if (!await installFishingWire(
        db,
        owner,
        fishingSessionEntity,
        id,
        wire,
        serverVersion: version,
      )) {
        return true;
      }
      final installed = await installedFishingWire(
        db,
        owner,
        fishingSessionEntity,
        id,
        wire,
      );
      await db
          .into(db.fishingSyncRecords)
          .insertOnConflictUpdate(
            FishingSyncRecordsCompanion.insert(
              ownerId: owner,
              entity: fishingSessionEntity,
              recordId: id,
              payload: jsonEncode(installed),
              baseline: Value(jsonEncode(wire)),
              serverVersion: Value(version),
              dirty: const Value(false),
              conflict: const Value(null),
              opId: const Value(null),
              sentPayload: const Value(null),
              updatedAt: DateTime.now().toUtc(),
            ),
          );
      await _guard(owner, generation);
      return false;
    });
  }

  Future<void> chooseActive(
    FishingSyncRecordRow expected,
    String selectedId,
  ) async {
    final owner = expected.ownerId;
    final generation = await _generation(owner);
    final row = await store.read(owner, expected.entity, expected.recordId);
    if (row == null ||
        row.conflict != expected.conflict ||
        row.payload != expected.payload) {
      throw const FishingResolutionCancelled();
    }
    final conflict = fishingObject(jsonDecode(row.conflict!));
    final remote = fishingObject(conflict['active']);
    final remoteId = remote['id']! as String;
    if (selectedId != row.recordId && selectedId != remoteId) {
      throw const FormatException('Invalid active fishing selection.');
    }
    final time =
        conflict['resolution_ended_at'] as String? ??
        DateTime.now().toUtc().toIso8601String();
    final request = {
      'selected_id': selectedId,
      'ended_at': time,
      'sessions': [
        {
          'id': row.recordId,
          'base_version': row.serverVersion,
          'data': fishingObject(jsonDecode(row.payload)),
        },
        {
          'id': remoteId,
          'base_version': remote['version'],
          'data': validateFishingWire(
            owner,
            fishingSessionEntity,
            remoteId,
            remote,
          ),
        },
      ],
    };
    await db.transaction(() async {
      await _guard(owner, generation);
      final fresh = await store.read(owner, row.entity, row.recordId);
      if (fresh?.conflict != row.conflict || fresh?.payload != row.payload) {
        throw const FishingResolutionCancelled();
      }
      await (db.update(db.fishingSyncRecords)..where(
            (r) =>
                r.ownerId.equals(owner) &
                r.entity.equals(row.entity) &
                r.recordId.equals(row.recordId),
          ))
          .write(
            FishingSyncRecordsCompanion(
              conflict: Value(
                jsonEncode({...conflict, 'resolution_ended_at': time}),
              ),
            ),
          );
    });
    final Map<String, dynamic> response;
    try {
      response = await api.post(
        '/sessions/resolve-active',
        accountId: owner,
        data: request,
      );
    } on ApiFailure catch (failure) {
      if (failure.status != 409) rethrow;
      final activeResponse = await api.get(
        '/sessions/active',
        accountId: owner,
      );
      final previousResponse = await api.get(
        '/sessions/$remoteId',
        accountId: owner,
      );
      await db.transaction(() async {
        await _guard(owner, generation);
        final fresh = await store.read(owner, row.entity, row.recordId);
        if (fresh?.payload != row.payload ||
            fresh?.conflict !=
                jsonEncode({...conflict, 'resolution_ended_at': time})) {
          throw const FishingResolutionCancelled();
        }
        final failures = (jsonDecode(fresh!.failureHistory) as List<Object?>)
          ..add({
            'choice': jsonDecode(fresh.conflict!),
            'code': 'active_selection_changed',
          });
        await (db.update(db.fishingSyncRecords)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.entity.equals(row.entity) &
                  r.recordId.equals(row.recordId),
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
        final previous = fishingObject(previousResponse['data']);
        if (previous['id'] != remoteId) {
          throw const FormatException('Fishing refresh scope mismatch.');
        }
        await store.stageRemote(
          owner,
          SyncChange(
            entity: fishingSessionEntity,
            id: remoteId,
            version: previous['version']! as int,
            deleted: false,
            data: validateFishingWire(
              owner,
              fishingSessionEntity,
              remoteId,
              previous,
            ),
          ),
        );
        final active = activeResponse['data'];
        if (active != null) {
          final next = fishingObject(active);
          final nextId = next['id']! as String;
          final wire = validateFishingWire(
            owner,
            fishingSessionEntity,
            nextId,
            next,
          );
          if (nextId != row.recordId) {
            await (db.update(db.fishingSyncRecords)..where(
                  (r) =>
                      r.ownerId.equals(owner) &
                      r.entity.equals(row.entity) &
                      r.recordId.equals(row.recordId),
                ))
                .write(
                  FishingSyncRecordsCompanion(
                    conflict: Value(
                      jsonEncode({
                        'active_conflict': true,
                        'active': {
                          'id': nextId,
                          'version': next['version'],
                          ...wire,
                        },
                      }),
                    ),
                  ),
                );
          }
        }
        await drainFishingInbox(db, owner);
        await _guard(owner, generation);
      });
      throw const FishingActiveSelectionChanged();
    }
    await db.transaction(() async {
      await _guard(owner, generation);
      final fresh = await store.read(owner, row.entity, row.recordId);
      if (fresh?.payload != row.payload ||
          fresh?.conflict !=
              jsonEncode({...conflict, 'resolution_ended_at': time})) {
        throw const FishingResolutionCancelled();
      }
      final records = fishingObject(response['data'])['records'];
      if (records is! List<Object?> || records.length != 2) {
        throw const FormatException('Incomplete fishing resolution.');
      }
      final byId = {
        for (final value in records)
          fishingObject(value)['id']: fishingObject(value),
      };
      if (!byId.keys.toSet().containsAll({row.recordId, remoteId})) {
        throw const FormatException('Fishing resolution scope mismatch.');
      }
      // Complete the loser first to preserve the local active constraint.
      final loserId = selectedId == row.recordId ? remoteId : row.recordId;
      for (final id in [loserId, selectedId]) {
        final result = byId[id]!;
        final wire = validateFishingWire(
          owner,
          fishingSessionEntity,
          id,
          result,
        );
        final session = fishingObject(wire['session']);
        if ((id == selectedId) != (session['ended_at'] == null)) {
          throw const FormatException('Fishing resolution state mismatch.');
        }
        if (!await installFishingWire(
          db,
          owner,
          fishingSessionEntity,
          id,
          wire,
          serverVersion: result['version']! as int,
        )) {
          throw const FishingResolutionCancelled();
        }
        final installed = await installedFishingWire(
          db,
          owner,
          fishingSessionEntity,
          id,
          wire,
        );
        await db
            .into(db.fishingSyncRecords)
            .insertOnConflictUpdate(
              FishingSyncRecordsCompanion.insert(
                ownerId: owner,
                entity: fishingSessionEntity,
                recordId: id,
                payload: jsonEncode(installed),
                baseline: Value(jsonEncode(wire)),
                serverVersion: Value(result['version']! as int),
                dirty: const Value(false),
                conflict: const Value(null),
                opId: const Value(null),
                sentPayload: const Value(null),
                updatedAt: DateTime.now().toUtc(),
              ),
            );
        await (db.delete(db.outbox)..where(
              (r) =>
                  r.entity.equals(fishingSessionEntity) & r.recordId.equals(id),
            ))
            .go();
        await (db.delete(db.fishingSyncInbox)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.entity.equals(fishingSessionEntity) &
                  r.recordId.equals(id),
            ))
            .go();
      }
      await _guard(owner, generation);
      await drainFishingInbox(db, owner);
    });
  }

  Future<void> chooseFields(
    FishingSyncRecordRow expected,
    Map<String, bool> localFields,
  ) => db.transaction(() async {
    final owner = expected.ownerId;
    final generation = await _generation(owner);
    final row = await store.read(owner, expected.entity, expected.recordId);
    if (row == null ||
        row.conflict != expected.conflict ||
        row.payload != expected.payload) {
      throw const FishingResolutionCancelled();
    }
    final conflict = fishingObject(jsonDecode(row.conflict!));
    final remote = fishingObject(conflict['remote']);
    final local = fishingObject(conflict['local']);
    final fields = (conflict['fields']! as List).cast<String>();
    if (!fields.every(localFields.containsKey)) {
      throw const FormatException('Every disputed field requires a choice.');
    }
    Map<String, Object?>? selected;
    if (row.entity == fishingEventEntity &&
        conflict['baseline'] != null &&
        !fields.contains('deleted')) {
      selected = mergeFishingCatch(
        fishingObject(conflict['baseline']),
        local,
        remote,
        choices: localFields,
      ).value;
    } else {
      selected = localFields.values.every((value) => value)
          ? local
          : localFields.values.every((value) => !value)
          ? remote
          : null;
    }
    if (selected == null) {
      throw const FormatException('Incompatible fishing choices.');
    }
    validateFishingWire(owner, row.entity, row.recordId, selected);
    if (!await installFishingWire(
      db,
      owner,
      row.entity,
      row.recordId,
      selected,
    )) {
      throw const FishingResolutionCancelled();
    }
    final installed = await installedFishingWire(
      db,
      owner,
      row.entity,
      row.recordId,
      selected,
    );
    final useRemote = fishingJsonEqual(selected, remote);
    await (db.update(db.fishingSyncRecords)..where(
          (r) =>
              r.ownerId.equals(owner) &
              r.entity.equals(row.entity) &
              r.recordId.equals(row.recordId),
        ))
        .write(
          FishingSyncRecordsCompanion(
            payload: Value(jsonEncode(installed)),
            baseline: Value(jsonEncode(remote)),
            serverVersion: Value(conflict['server_version']! as int),
            dirty: Value(!useRemote),
            conflict: const Value(null),
            opId: const Value(null),
            sentPayload: const Value(null),
          ),
        );
    await _guard(owner, generation);
  });
}

class FishingResolutionCancelled implements Exception {
  const new();
}

class FishingActiveSelectionChanged implements Exception {
  const new();
}
