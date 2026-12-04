import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/fishing_pressure/domain/pressure_consent.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

const pressureConsentEntity = 'fishing_pressure_consent';
String _key(String owner) => 'pressure-consent/v1/$owner';
String _intentKey(String owner) => 'pressure-consent-intent/v1/$owner';

Future<Map<String, Object?>?> _intent(AppDatabase db, String owner) async {
  final row = await (db.select(
    db.syncState,
  )..where((r) => r.key.equals(_intentKey(owner)))).getSingleOrNull();
  return row == null ? null : jsonDecode(row.value) as Map<String, Object?>;
}

Future<void> _enqueue(
  AppDatabase db,
  SyncQueue queue,
  String owner,
  bool enabled,
  int? version,
) async {
  await queue.enqueueUpsert(
    entity: pressureConsentEntity,
    recordId: owner,
    baseVersion: version,
    data: {'enabled': enabled},
  );
  final op =
      await (db.select(db.outbox)
            ..where(
              (o) =>
                  o.entity.equals(pressureConsentEntity) &
                  o.recordId.equals(owner),
            )
            ..orderBy([(o) => OrderingTerm.desc(o.id)])
            ..limit(1))
          .getSingle();
  await db
      .into(db.syncState)
      .insertOnConflictUpdate(
        SyncStateCompanion.insert(
          key: _intentKey(owner),
          value: jsonEncode({
            'enabled': enabled,
            'base_version': version,
            'op_id': op.opId,
          }),
        ),
      );
}

/// Confirmed state and outstanding owner intent stay distinct while offline.
class PressureConsentRepository {
  const new(this.db, this.queue, this.context, this.onChanged);
  final AppDatabase db;
  final SyncQueue queue;
  final MediaOwnerContext Function() context;
  final void Function() onChanged;

  Stream<PressureConsent> watch(String owner) => db
      .customSelect('SELECT 1', readsFrom: {db.syncState, db.outbox})
      .watch()
      .asyncMap((_) => read(owner));

  Future<PressureConsent> read(String owner) async {
    final row = await (db.select(
      db.syncState,
    )..where((r) => r.key.equals(_key(owner)))).getSingleOrNull();
    final saved = row == null
        ? <String, Object?>{}
        : jsonDecode(row.value) as Map<String, Object?>;
    final pending =
        await (db.select(db.outbox)
              ..where(
                (o) =>
                    o.entity.equals(pressureConsentEntity) &
                    o.recordId.equals(owner) &
                    o.status.isInValues([
                      OutboxStatus.pending,
                      OutboxStatus.processing,
                      OutboxStatus.retry,
                    ]),
              )
              ..orderBy([(o) => OrderingTerm.desc(o.id)])
              ..limit(1))
            .getSingleOrNull();
    final desired = await _intent(db, owner);
    return PressureConsent(
      enabled: desired != null
          ? desired['enabled'] == true
          : pending == null
          ? saved['enabled'] == true
          : outboxData(pending)['enabled'] == true,
      version: saved['version'] as int?,
      pending:
          desired != null && desired['rejected'] != true || pending != null,
      failed: desired?['rejected'] == true,
      conflict: saved['conflict'] == true,
    );
  }

  Future<bool> setEnabled(String owner, bool enabled) async {
    final captured = context();
    bool current() =>
        captured.ownerId == owner &&
        captured.cloudAllowed &&
        context().ownerId == owner &&
        context().cloudAllowed &&
        context().sessionEpoch == captured.sessionEpoch;
    if (!current()) return false;
    final saved = await db.transaction(() async {
      final account = await (db.select(
        db.syncState,
      )..where((r) => r.key.equals('account'))).getSingleOrNull();
      final ending = await (db.select(
        db.syncState,
      )..where((r) => r.key.equals('session_ending'))).getSingleOrNull();
      if (!current() ||
          account == null ||
          ending != null ||
          (jsonDecode(account.value) as Map<String, Object?>)['id'] != owner) {
        return false;
      }
      final state = await read(owner);
      // Require a baseline before granting. Revocation needs no baseline.
      if (enabled && state.version == null) return false;
      if (!current()) return false;
      await _enqueue(db, queue, owner, enabled, state.version);
      if (!current()) throw StateError('Consent actor changed');
      return true;
    });
    if (saved && current()) onChanged();
    return saved;
  }
}

class PressureConsentSyncHandler
    implements SyncEntityHandler, SyncPreparation, SyncRejectionObserver {
  const new(this.db);
  final AppDatabase db;
  @override
  String get entity => pressureConsentEntity;
  @override
  Future<void> applyRemote(SyncChange change) =>
      _store(change.id, change.version, change.data!);
  @override
  Future<void> onApplied(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) async {
    await _store(op.recordId, version, record);
    await _complete(op);
  }

  @override
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) async {
    // Never automatically rebase an old grant over a newer revocation.
    await _store(
      op.recordId,
      version,
      record,
      conflict: outboxData(op)['enabled'] == true && record['enabled'] != true,
    );
    if (outboxData(op)['enabled'] == true) await _complete(op);
    return outboxData(op)['enabled'] == false ? {'enabled': false} : null;
  }

  @override
  Future<void> onRejected(OutboxData op, String code) async {
    final desired = await _intent(db, op.recordId);
    if (desired?['op_id'] != op.opId) return;
    await db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: _intentKey(op.recordId),
            value: jsonEncode({...desired!, 'rejected': true}),
          ),
        );
  }

  Future<void> _complete(OutboxData op) async {
    final desired = await _intent(db, op.recordId);
    if (desired?['op_id'] == op.opId &&
        desired?['enabled'] == outboxData(op)['enabled']) {
      await (db.delete(
        db.syncState,
      )..where((r) => r.key.equals(_intentKey(op.recordId)))).go();
    }
  }

  @override
  Future<void> preparePush() => db.transaction(() async {
    final account = await (db.select(
      db.syncState,
    )..where((r) => r.key.equals('account'))).getSingleOrNull();
    final ending = await (db.select(
      db.syncState,
    )..where((r) => r.key.equals('session_ending'))).getSingleOrNull();
    if (account == null || ending != null) return;
    final owner =
        (jsonDecode(account.value) as Map<String, Object?>)['id']! as String;
    final desired = await _intent(db, owner);
    final queue = SyncQueue(db);
    if (desired == null ||
        desired['rejected'] == true ||
        await queue.hasUnsent(entity, owner)) {
      return;
    }
    await _enqueue(
      db,
      queue,
      owner,
      desired['enabled']! as bool,
      desired['base_version'] as int?,
    );
  });

  Future<void> _store(
    String owner,
    int version,
    Map<String, Object?> record, {
    bool conflict = false,
  }) {
    if (record['enabled'] is! bool) {
      throw const FormatException('Invalid pressure consent');
    }
    return db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: _key(owner),
            value: jsonEncode({
              'enabled': record['enabled'],
              'version': version,
              'conflict': conflict,
            }),
          ),
        );
  }
}

final pressureConsentRepositoryProvider = Provider<PressureConsentRepository>(
  (ref) => PressureConsentRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(syncQueueProvider),
    () => ref.read(mediaOwnerContextProvider),
    () => ref.read(syncCoordinatorProvider).requestSync(),
  ),
);
final StreamProviderFamily<PressureConsent, String> pressureConsentProvider =
    StreamProvider.autoDispose.family<PressureConsent, String>(
      (ref, owner) => ref.watch(pressureConsentRepositoryProvider).watch(owner),
    );
