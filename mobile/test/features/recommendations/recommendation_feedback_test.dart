import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_feedback_repository.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_feedback_sync_handler.dart';
import 'package:flutter_test/flutter_test.dart';

const owner = '10000000-0000-4000-8000-000000000001';
const target = '20000000-0000-5000-8000-000000000001';

void main() {
  late AppDatabase db;
  late RecommendationFeedbackRepository repository;
  late RecommendationFeedbackSyncHandler handler;
  var signedIn = true;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    signedIn = true;
    repository = RecommendationFeedbackRepository(
      db,
      isOwner: (id) => signedIn && id == owner,
    );
    handler = RecommendationFeedbackSyncHandler(db);
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': owner}),
          ),
        );
  });
  tearDown(() => db.close());

  Future<RecommendationFeedbackRow> saved() =>
      db.select(db.recommendationFeedback).getSingle();

  test('offline votes are atomic and repeated edits coalesce', () async {
    await repository.choose(owner, target, 'helped');
    await repository.choose(owner, target, 'not_tried');
    expect((await saved()).pendingResponse, 'not_tried');
    final operation = await db.select(db.outbox).getSingle();
    expect(jsonDecode(operation.data), {'response': 'not_tried'});
    expect(operation.baseVersion, isNull);
    await handler.onApplied(operation, 2, {'response': 'not_tried'});
    expect((await saved()).pendingResponse, isNull);
    expect((await saved()).response, 'not_tried');
  });

  test(
    'acknowledging an in-flight vote preserves a newer local choice',
    () async {
      await repository.choose(owner, target, 'helped');
      final old = await db.select(db.outbox).getSingle();
      await SyncQueue(db).markProcessing([old]);
      await repository.choose(owner, target, 'not_helped');
      await handler.onApplied(old, 2, {'response': 'helped'});
      expect((await saved()).pendingResponse, 'not_helped');
      final newer = await (db.select(
        db.outbox,
      )..where((o) => o.id.isNotValue(old.id))).getSingle();
      expect(newer.baseVersion, 2);
    },
  );

  test(
    'a conflicting remote vote is retained until an explicit choice',
    () async {
      await repository.choose(owner, target, 'helped');
      final operation = await db.select(db.outbox).getSingle();
      expect(
        await handler.onConflict(operation, 3, {'response': 'not_helped'}),
        isNull,
      );
      await SyncQueue(db).remove(operation);
      await handler.preparePush();
      expect(await db.select(db.outbox).get(), isEmpty);
      expect((await saved()).conflict, isTrue);
      expect((await saved()).response, 'not_helped');
      expect((await saved()).pendingResponse, 'helped');
      await repository.choose(owner, target, 'helped');
      expect((await saved()).conflict, isFalse);
      expect((await db.select(db.outbox).getSingle()).baseVersion, 3);
    },
  );

  test(
    'sign-out preserves private intent and same-owner sign-in restores it',
    () async {
      await repository.choose(owner, target, 'helped');
      await db.clearAll();
      signedIn = false;
      expect((await saved()).pendingResponse, 'helped');
      await repository.choose(owner, target, 'not_helped');
      expect((await saved()).pendingResponse, 'helped');
      expect(await repository.watch(owner, target).first, isNull);
      await handler.preparePush();
      expect(await db.select(db.outbox).get(), isEmpty);
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': 'other'}),
            ),
          );
      await handler.preparePush();
      expect(await db.select(db.outbox).get(), isEmpty);
      await db
          .into(db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode({'id': owner}),
            ),
          );
      signedIn = true;
      await handler.preparePush();
      expect(jsonDecode((await db.select(db.outbox).getSingle()).data), {
        'response': 'helped',
      });
    },
  );

  test(
    'logout during a write rolls back the choice and queue together',
    () async {
      var reads = 0;
      final guarded = RecommendationFeedbackRepository(
        db,
        isOwner: (_) => ++reads < 3,
      );
      await guarded.choose(owner, target, 'helped');
      expect(await db.select(db.recommendationFeedback).get(), isEmpty);
      expect(await db.select(db.outbox).get(), isEmpty);
    },
  );

  test('a permanent rejection keeps the choice visible for review', () async {
    await repository.choose(owner, target, 'helped');
    final op = await db.select(db.outbox).getSingle();
    await SyncQueue(db).markFailed(op, 'not_found');
    await handler.onRejected(op, 'not_found');
    expect((await saved()).pendingResponse, 'helped');
    expect((await saved()).conflict, isTrue);
    await handler.preparePush();
    expect(await SyncQueue(db).due(), isEmpty);
  });

  test('older pulls cannot roll back an acknowledged vote', () async {
    await handler.applyRemote(
      const SyncChange(
        entity: feedbackEntity,
        id: target,
        version: 4,
        deleted: false,
        data: {'response': 'helped'},
      ),
    );
    await handler.applyRemote(
      const SyncChange(
        entity: feedbackEntity,
        id: target,
        version: 2,
        deleted: false,
        data: {'response': 'not_tried'},
      ),
    );
    expect((await saved()).response, 'helped');
    expect((await saved()).version, 4);
  });

  test('legacy deliveries have no fabricated IDs '
      'and malformed targets fail closed', () {
    expect(feedbackIds({}, 1), [null]);
    expect(
      feedbackIds({
        'feedback_ids': [target],
      }, 1),
      [target],
    );
    expect(
      () => feedbackIds({
        'feedback_ids': [target, target],
      }, 2),
      throwsFormatException,
    );
    expect(
      () => feedbackIds({
        'feedback_ids': ['invalid'],
      }, 1),
      throwsFormatException,
    );
    expect(() => feedbackIds({'feedback_ids': []}, 1), throwsFormatException);
  });
}
