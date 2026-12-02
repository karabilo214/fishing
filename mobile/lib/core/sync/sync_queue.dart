import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:uuid/uuid.dart';

/// Persistent queue of local changes (docs/OFFLINE_SYNC.md).
class SyncQueue {
  new(this._db, {DateTime Function()? clock, this._uuid = const Uuid()})
    : _clock = clock ?? DateTime.now;

  static const _baseDelay = Duration(seconds: 5);
  static const _maxDelay = Duration(hours: 1);

  final AppDatabase _db;
  final DateTime Function() _clock;
  final Uuid _uuid;

  /// Queues an upsert. Several edits of the same record before they are sent
  /// are merged into one operation (fewer requests, same final state).
  Future<void> enqueueUpsert({
    required String entity,
    required String recordId,
    required int? baseVersion,
    required Map<String, Object?> data,
  }) => _db.transaction(() async {
    final now = _clock();
    final pending =
        await (_db.select(_db.outbox)..where(
              (o) =>
                  o.entity.equals(entity) &
                  o.recordId.equals(recordId) &
                  o.action.equals('upsert') &
                  o.status.equalsValue(OutboxStatus.pending),
            ))
            .getSingleOrNull();

    if (pending != null) {
      final merged = mergeChanges(
        jsonDecode(pending.data) as Map<String, Object?>,
        data,
      );
      await (_db.update(
        _db.outbox,
      )..where((o) => o.id.equals(pending.id))).write(
        OutboxCompanion(data: Value(jsonEncode(merged)), updatedAt: Value(now)),
      );
      return;
    }

    await _db
        .into(_db.outbox)
        .insert(
          OutboxCompanion.insert(
            opId: _uuid.v4(),
            entity: entity,
            recordId: recordId,
            action: 'upsert',
            baseVersion: Value(baseVersion),
            data: jsonEncode(data),
            status: OutboxStatus.pending,
            createdAt: now,
            updatedAt: now,
          ),
        );
  });

  /// Operations ready to be sent, oldest first.
  Future<List<OutboxData>> due({int limit = 100, int? afterId}) {
    final now = _clock();
    return (_db.select(_db.outbox)
          ..where(
            (o) =>
                (o.status.equalsValue(OutboxStatus.pending) |
                    (o.status.equalsValue(OutboxStatus.retry) &
                        (o.nextAttemptAt.isNull() |
                            o.nextAttemptAt.isSmallerOrEqualValue(now)))) &
                (afterId == null
                    ? const Constant(true)
                    : o.id.isBiggerThanValue(afterId)),
          )
          ..orderBy([(o) => OrderingTerm.asc(o.id)])
          ..limit(limit))
        .get();
  }

  Future<bool> hasUnsent(String entity, String recordId) async {
    final count =
        await (_db.selectOnly(_db.outbox)
              ..addColumns([_db.outbox.id.count()])
              ..where(
                _db.outbox.entity.equals(entity) &
                    _db.outbox.recordId.equals(recordId) &
                    _db.outbox.status.isInValues([
                      OutboxStatus.pending,
                      OutboxStatus.processing,
                      OutboxStatus.retry,
                    ]),
              ))
            .map((row) => row.read(_db.outbox.id.count()))
            .getSingle();
    return (count ?? 0) > 0;
  }

  Future<void> markProcessing(List<OutboxData> ops) =>
      _setStatus(ops.map((o) => o.id), OutboxStatus.processing);

  /// Accepted by the server: the entry is no longer needed.
  Future<void> remove(OutboxData op) =>
      (_db.delete(_db.outbox)..where((o) => o.id.equals(op.id))).go();

  /// Network or server failure: try again later with exponential backoff.
  Future<void> scheduleRetry(Iterable<OutboxData> ops, String error) async {
    final now = _clock();
    for (final op in ops) {
      final attempts = op.attempts + 1;
      final delayMs = min(
        _baseDelay.inMilliseconds * pow(2, attempts - 1),
        _maxDelay.inMilliseconds,
      ).toInt();
      await (_db.update(_db.outbox)..where((o) => o.id.equals(op.id))).write(
        OutboxCompanion(
          status: const Value(OutboxStatus.retry),
          attempts: Value(attempts),
          nextAttemptAt: Value(now.add(Duration(milliseconds: delayMs))),
          lastError: Value(error),
          updatedAt: Value(now),
        ),
      );
    }
  }

  /// Rejected by the server: kept for the user to see, never re-sent as is.
  Future<void> markFailed(OutboxData op, String code) =>
      (_db.update(_db.outbox)..where((o) => o.id.equals(op.id))).write(
        OutboxCompanion(
          status: const Value(OutboxStatus.failed),
          lastError: Value(code),
          updatedAt: Value(_clock()),
        ),
      );

  /// After a crash during a push, "processing" entries are sent again
  /// (safe: the server deduplicates by op_id).
  Future<void> recoverInterrupted() =>
      (_db.update(_db.outbox)
            ..where((o) => o.status.equalsValue(OutboxStatus.processing)))
          .write(const OutboxCompanion(status: Value(OutboxStatus.retry)));

  Future<void> _setStatus(Iterable<int> ids, OutboxStatus status) =>
      (_db.update(_db.outbox)..where((o) => o.id.isIn(ids))).write(
        OutboxCompanion(status: Value(status), updatedAt: Value(_clock())),
      );
}

/// Merges a newer partial change into an older one. Nested objects (e.g.
/// `units`) are merged key by key, so earlier edits of other keys survive.
Map<String, Object?> mergeChanges(
  Map<String, Object?> older,
  Map<String, Object?> newer,
) => {
  ...older,
  for (final MapEntry(:key, :value) in newer.entries)
    key: value is Map<String, Object?> && older[key] is Map<String, Object?>
        ? mergeChanges(older[key]! as Map<String, Object?>, value)
        : value,
};
