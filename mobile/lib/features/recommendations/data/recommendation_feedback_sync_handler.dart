import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_feedback_repository.dart';

class RecommendationFeedbackSyncHandler
    implements SyncEntityHandler, SyncPreparation, SyncRejectionObserver {
  const new(this.db);
  final AppDatabase db;
  @override
  String get entity => feedbackEntity;

  Future<RecommendationFeedbackRow?> _row(String owner, String id) =>
      (db.select(db.recommendationFeedback)
            ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
          .getSingleOrNull();

  @override
  Future<void> preparePush() => db.transaction(() async {
    final owner = await feedbackAccount(db);
    if (owner == null) return;
    final rows =
        await (db.select(db.recommendationFeedback)..where(
              (r) =>
                  r.ownerId.equals(owner) &
                  r.pendingResponse.isNotNull() &
                  r.conflict.equals(false),
            ))
            .get();
    final queue = SyncQueue(db);
    for (final row in rows) {
      if (!await queue.hasUnsent(entity, row.id)) {
        final rejected =
            await (db.select(db.outbox)..where(
                  (o) =>
                      o.entity.equals(entity) &
                      o.recordId.equals(row.id) &
                      o.status.equalsValue(OutboxStatus.failed),
                ))
                .get();
        if (rejected.isNotEmpty) continue;
        await queue.enqueueUpsert(
          entity: entity,
          recordId: row.id,
          baseVersion: row.version,
          data: {'response': row.pendingResponse},
        );
      }
    }
  });

  @override
  Future<void> applyRemote(SyncChange change) => db.transaction(() async {
    final owner = await feedbackAccount(db);
    if (owner == null) return;
    final old = await _row(owner, change.id);
    if (change.deleted || change.data == null) {
      throw const FormatException('Invalid feedback record.');
    }
    await _store(
      owner,
      change.id,
      change.version,
      change.data!,
      old?.pendingResponse,
      old?.conflict ?? false,
    );
  });

  @override
  Future<void> onApplied(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) => db.transaction(() async {
    final owner = await feedbackAccount(db);
    if (owner == null || !await _exists(op)) return;
    final old = await _row(owner, op.recordId);
    final sent = (jsonDecode(op.data) as Map<String, Object?>)['response'];
    final pending = old?.pendingResponse == sent ? null : old?.pendingResponse;
    await _store(owner, op.recordId, version, record, pending, false);
    await (db.update(db.outbox)..where(
          (r) =>
              r.entity.equals(entity) &
              r.recordId.equals(op.recordId) &
              r.id.isNotValue(op.id),
        ))
        .write(OutboxCompanion(baseVersion: Value(version)));
  });

  @override
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) => db.transaction(() async {
    final owner = await feedbackAccount(db);
    if (owner == null || !await _exists(op)) return null;
    final old = await _row(owner, op.recordId);
    await _store(
      owner,
      op.recordId,
      version,
      record,
      old?.pendingResponse,
      true,
    );
    // Preserve the intent until an explicit new choice.
    // Never automatically overwrite another device.
    await (db.delete(db.outbox)..where(
          (r) =>
              r.entity.equals(entity) &
              r.recordId.equals(op.recordId) &
              r.id.isNotValue(op.id),
        ))
        .go();
    return null;
  });

  @override
  Future<void> onRejected(OutboxData operation, String code) => db.transaction(
    () async {
      final owner = await feedbackAccount(db);
      if (owner == null || !await _exists(operation)) return;
      await (db.update(db.recommendationFeedback)..where(
            (row) =>
                row.ownerId.equals(owner) & row.id.equals(operation.recordId),
          ))
          .write(const RecommendationFeedbackCompanion(conflict: Value(true)));
    },
  );

  Future<bool> _exists(OutboxData op) async =>
      await (db.select(db.outbox)
            ..where((r) => r.id.equals(op.id) & r.opId.equals(op.opId)))
          .getSingleOrNull() !=
      null;

  Future<void> _store(
    String owner,
    String id,
    int version,
    Map<String, Object?> record,
    String? pending,
    bool conflict,
  ) async {
    final response = record['response'];
    if (version < 1 ||
        response != null && !feedbackResponses.contains(response)) {
      throw const FormatException('Invalid feedback response.');
    }
    final old = await _row(owner, id);
    if (old?.version != null && old!.version! > version) return;
    await db
        .into(db.recommendationFeedback)
        .insertOnConflictUpdate(
          RecommendationFeedbackCompanion.insert(
            ownerId: owner,
            id: id,
            version: Value(version),
            response: Value(response as String?),
            pendingResponse: Value(pending),
            conflict: Value(conflict),
          ),
        );
  }
}
