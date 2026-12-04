import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/session_epoch.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation_feedback.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

export 'package:fishtactix/features/recommendations/domain/recommendation_feedback.dart';

/// Durable intent stays with its owner when the transient outbox is cleared.
class RecommendationFeedbackRepository {
  const new(this.db, {required this.isOwner});
  final AppDatabase db;
  final bool Function(String) isOwner;

  Stream<RecommendationFeedbackRow?> watch(String owner, String id) =>
      (db.select(db.recommendationFeedback)
            ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
          .watchSingleOrNull()
          .map((row) => isOwner(owner) ? row : null);

  Future<void> choose(String owner, String id, String response) async {
    try {
      await db.transaction(() async {
        if (!isOwner(owner)) return;
        if (!feedbackResponses.contains(response) || !isFeedbackId(id)) {
          throw const FormatException('Invalid feedback.');
        }
        final old =
            await (db.select(db.recommendationFeedback)
                  ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
                .getSingleOrNull();
        if (!isOwner(owner)) return;
        await db
            .into(db.recommendationFeedback)
            .insertOnConflictUpdate(
              RecommendationFeedbackCompanion.insert(
                ownerId: owner,
                id: id,
                response: Value(old?.response),
                pendingResponse: Value(response),
                version: Value(old?.version),
                conflict: const Value(false),
              ),
            );
        await SyncQueue(db).enqueueUpsert(
          entity: feedbackEntity,
          recordId: id,
          baseVersion: old?.version,
          data: {'response': response},
        );
        if (!isOwner(owner)) throw const _FeedbackSessionChanged();
      });
    } on _FeedbackSessionChanged {
      // The transaction rolled back when logout raced the write.
    }
  }
}

class _FeedbackSessionChanged implements Exception {
  const new();
}

final recommendationFeedbackRepositoryProvider =
    Provider<RecommendationFeedbackRepository>((ref) {
      final epoch = ref.watch(sessionEpochProvider);
      return RecommendationFeedbackRepository(
        ref.watch(appDatabaseProvider),
        isOwner: (owner) =>
            ref.mounted &&
            !epoch.ending &&
            ref.read(sessionEpochProvider).value == epoch.value &&
            ref.read(recommendationOwnerProvider) == owner,
      );
    });

final StreamProviderFamily<
  RecommendationFeedbackRow?,
  ({String owner, String id})
>
recommendationFeedbackProvider = StreamProvider.autoDispose
    .family<RecommendationFeedbackRow?, ({String owner, String id})>(
      (ref, key) => ref
          .watch(recommendationFeedbackRepositoryProvider)
          .watch(key.owner, key.id),
    );

Future<String?> feedbackAccount(AppDatabase db) async {
  final row = await (db.select(
    db.syncState,
  )..where((r) => r.key.equals('account'))).getSingleOrNull();
  return row == null
      ? null
      : (jsonDecode(row.value) as Map<String, Object?>)['id'] as String?;
}
