// Synthetic owners and conditions; no application database.
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_handler.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_store.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_wire.dart';
import 'package:flutter_test/flutter_test.dart';

void main() => fishingSyncTests();

void fishingSyncTests({Map<String, Object?> Function()? fixtureLoader}) {
  late AppDatabase db;
  late Map<String, Object?> fixture;
  late String owner;
  late String sessionId;
  late String eventId;
  Map<String, Object?> value(String name) =>
      fishingObject(jsonDecode(jsonEncode(fixture[name])));
  Future<void> account(String id) => db
      .into(db.syncState)
      .insertOnConflictUpdate(
        SyncStateCompanion.insert(
          key: 'account',
          value: jsonEncode({'id': id}),
        ),
      );
  setUp(() async {
    fixture =
        fixtureLoader?.call() ??
        fishingObject(
          jsonDecode(
            File('../backend/tests/Fixtures/fishing-sync-v1.json')
                .readAsStringSync(),
          ),
        );
    owner = fixture['owner_id']! as String;
    sessionId = fixture['session_id']! as String;
    eventId = fixture['event_id']! as String;
    db = AppDatabase(NativeDatabase.memory());
    await account(owner);
  });
  tearDown(() => db.close());

  test('shared PHP/Dart fixture keeps unknown fields and client revisions', () {
    for (final (entity, key, id) in [
      (fishingSessionEntity, 'session', sessionId),
      (fishingEventEntity, 'event', eventId),
    ]) {
      final original = value(key);
      expect(validateFishingWire(owner, entity, id, original), original);
      expect(
        () => validateFishingWire(
          '10000000-0000-4000-8000-000000000002',
          entity,
          id,
          original,
        ),
        throwsFormatException,
      );
    }
    expect(fishingObject(value('event')['catch_details'])['version'], 7);
    final input = fishingObject(
      fishingObject(value('event')['catch_details'])['input'],
    );
    expect(input['quantity'], isNull);
    expect(input['photo_ids'], isEmpty);
    final withMetadata = {
      ...value('event'),
      'id': eventId,
      'version': 22,
      'deleted': false,
    };
    expect(
      validateFishingWire(owner, fishingEventEntity, eventId, withMetadata),
      value('event'),
    );
  });

  test('known absent card merges independent first-save fields', () {
    final baseline = value('event')..['catch_details'] = null;
    final local = value('event');
    final remote = value('event');
    fishingObject(fishingObject(local['catch_details'])['input'])['quantity'] =
        2;
    fishingObject(fishingObject(remote['catch_details'])['input'])['notes'] =
        'remote note';
    // Clear the fixture note on our side: it did not exist in the empty card.
    fishingObject(fishingObject(local['catch_details'])['input'])['notes'] =
        null;
    final result = mergeFishingCatch(baseline, local, remote);
    expect(result.conflicts, isEmpty);
    expect(
      fishingObject(
        fishingObject(result.value!['catch_details'])['input'],
      )['quantity'],
      2,
    );
  });

  test('independent fields merge but disputed values remain explicit', () {
    final baseline = value('event');
    final local = value('event');
    final remote = value('event');
    fishingObject(fishingObject(local['catch_details'])['input'])['quantity'] =
        2;
    fishingObject(fishingObject(remote['catch_details'])['input'])['notes'] =
        'remote note';
    expect(mergeFishingCatch(baseline, local, remote).value, isNotNull);
    fishingObject(fishingObject(remote['catch_details'])['input'])['quantity'] =
        3;
    expect(mergeFishingCatch(baseline, local, remote).value, isNull);
  });

  test('invalid merged outcomes and delete versus edit never auto-resolve', () {
    final baseline = value('event');
    final local = value('event');
    final remote = value('event');
    fishingObject(fishingObject(local['catch_details'])['input'])['quantity'] =
        2;
    fishingObject(fishingObject(remote['catch_details'])['input'])['outcomes'] =
        {'retained': 3, 'released': 0, 'unknown': 0};
    expect(mergeFishingCatch(baseline, local, remote).value, isNull);
    fishingObject(remote['event'])['deleted'] = true;
    expect(
      mergeFishingCatch(baseline, local, remote).conflicts,
      contains('deleted'),
    );
  });

  test(
    'child-before-parent is durable and same ordinals remain distinct',
    () async {
      final events = FishingSyncHandler(db, fishingEventEntity);
      await events.applyRemote(
        SyncChange(
          entity: fishingEventEntity,
          id: eventId,
          version: 9,
          deleted: false,
          data: value('event'),
        ),
      );
      expect(await db.select(db.fishingEvents).get(), isEmpty);
      expect(await db.select(db.fishingSyncInbox).get(), hasLength(1));
      await FishingSyncHandler(db, fishingSessionEntity).applyRemote(
        SyncChange(
          entity: fishingSessionEntity,
          id: sessionId,
          version: 11,
          deleted: false,
          data: value('session'),
        ),
      );
      expect((await db.select(db.fishingEvents).get()).single.version, 3);
      expect(
        (await FishingSyncStore(
          db,
        ).read(owner, fishingEventEntity, eventId))!.serverVersion,
        9,
      );
      final second = value('event');
      const otherId = '30000000-0000-4000-8000-000000000002';
      fishingObject(second['event'])['id'] = otherId;
      fishingObject(second['catch_details'])['event_id'] = otherId;
      await events.applyRemote(
        SyncChange(
          entity: fishingEventEntity,
          id: otherId,
          version: 1,
          deleted: false,
          data: second,
        ),
      );
      expect(await db.select(db.fishingEvents).get(), hasLength(2));
      expect(await db.select(db.fishingSyncInbox).get(), isEmpty);
    },
  );

  test('retained journal rebuilds identical operation after logout', () async {
    await installFishingWire(
      db,
      owner,
      fishingSessionEntity,
      sessionId,
      value('session'),
    );
    final store = FishingSyncStore(db);
    await store.session(owner, sessionId);
    final handler = FishingSyncHandler(db, fishingSessionEntity);
    await handler.preparePush();
    final first = (await db.select(db.outbox).get()).single;
    await db.clearAll();
    expect(await db.select(db.outbox).get(), isEmpty);
    await account('10000000-0000-4000-8000-000000000002');
    await handler.preparePush();
    expect(await db.select(db.outbox).get(), isEmpty);
    await account(owner);
    await handler.preparePush();
    final restored = (await db.select(db.outbox).get()).single;
    expect(restored.opId, first.opId);
    expect(restored.data, first.data);
  });

  test(
    'in-flight acknowledgement never overwrites a newer local completion',
    () async {
      await installFishingWire(
        db,
        owner,
        fishingSessionEntity,
        sessionId,
        value('session'),
      );
      final store = FishingSyncStore(db);
      await store.session(owner, sessionId);
      final handler = FishingSyncHandler(db, fishingSessionEntity);
      await handler.preparePush();
      final op = (await db.select(db.outbox).get()).single;
      final later = value('session');
      fishingObject(later['session'])['ended_at'] = '2026-12-03T11:00:00.000Z';
      fishingObject(later['session'])['version'] = 5;
      await installFishingWire(
        db,
        owner,
        fishingSessionEntity,
        sessionId,
        later,
      );
      await store.session(owner, sessionId);
      await handler.onApplied(op, 12, {
        ...value('session'),
        'id': sessionId,
        'version': 12,
        'deleted': false,
      });
      final row = await store.read(owner, fishingSessionEntity, sessionId);
      expect(row!.dirty, isTrue);
      expect(row.serverVersion, 12);
      expect(
        (await db.select(db.fishingSessions).get()).single.status,
        'completed',
      );
    },
  );

  test(
    'active conflict cannot change submitted UUID or server version',
    () async {
      await installFishingWire(
        db,
        owner,
        fishingSessionEntity,
        sessionId,
        value('session'),
      );
      final store = FishingSyncStore(db);
      await store.session(owner, sessionId);
      final handler = FishingSyncHandler(db, fishingSessionEntity);
      await handler.preparePush();
      final op = (await db.select(db.outbox).get()).single;
      await handler.onConflict(op, 0, {
        'active_conflict': true,
        'active': {
          'id': '20000000-0000-4000-8000-000000000002',
          'version': 8,
          'session': {
            ...fishingObject(value('session')['session']),
            'id': '20000000-0000-4000-8000-000000000002',
          },
          'completion_evidence': null,
        },
      });
      final row = await store.read(owner, fishingSessionEntity, sessionId);
      expect(row!.serverVersion, isNull);
      expect(row.conflict, isNotNull);
      expect(
        fishingObject(jsonDecode(row.payload))['session'],
        value('session')['session'],
      );
    },
  );
  test('empty JSON objects in historical conditions stay objects', () {
    final original = value('empty_object_session');
    expect(
      validateFishingWire(owner, fishingSessionEntity, sessionId, original),
      original,
    );
  });

  test(
    'remote same client version advances local CAS without altering baseline',
    () async {
      final sessionHandler = FishingSyncHandler(db, fishingSessionEntity);
      final eventHandler = FishingSyncHandler(db, fishingEventEntity);
      await sessionHandler.applyRemote(
        SyncChange(
          entity: fishingSessionEntity,
          id: sessionId,
          version: 1,
          deleted: false,
          data: value('session'),
        ),
      );
      await eventHandler.applyRemote(
        SyncChange(
          entity: fishingEventEntity,
          id: eventId,
          version: 1,
          deleted: false,
          data: value('event'),
        ),
      );
      final revised = value('event');
      fishingObject(fishingObject(revised['catch_details'])['input'])['notes'] =
          'other device same client revision';
      await eventHandler.applyRemote(
        SyncChange(
          entity: fishingEventEntity,
          id: eventId,
          version: 2,
          deleted: false,
          data: revised,
        ),
      );
      expect((await db.select(db.catchDetails).get()).single.version, 8);
      final journal = await FishingSyncStore(db)
          .read(owner, fishingEventEntity, eventId);
      expect(
        fishingObject(
          fishingObject(jsonDecode(journal!.baseline!))['catch_details'],
        )['version'],
        7,
      );
      expect(
        fishingObject(
          fishingObject(jsonDecode(journal.payload))['catch_details'],
        )['version'],
        8,
      );
    },
  );

  test(
    'explicit event tombstone retains details and removes active contributions',
    () async {
      await FishingSyncHandler(db, fishingSessionEntity).applyRemote(
        SyncChange(
          entity: fishingSessionEntity,
          id: sessionId,
          version: 1,
          deleted: false,
          data: value('session'),
        ),
      );
      final deleted = value('deleted_event');
      await FishingSyncHandler(db, fishingEventEntity).applyRemote(
        SyncChange(
          entity: fishingEventEntity,
          id: eventId,
          version: 4,
          deleted: true,
          data: deleted,
        ),
      );
      expect((await db.select(db.fishingEvents).get()).single.deleted, isTrue);
      expect((await db.select(db.catchDetails).get()).single.deleted, isTrue);
      expect(await db.select(db.catchPhotoLinks).get(), isEmpty);
    },
  );
  test(
    'shared fixture pull then local completion preserves immutable input',
    () async {
      await FishingSyncHandler(db, fishingSessionEntity).applyRemote(
        SyncChange(
          entity: fishingSessionEntity,
          id: sessionId,
          version: 11,
          deleted: false,
          data: value('session'),
        ),
      );
      final repository = FishingSessionRepository(
        db,
        isOwner: (id) => id == owner,
        epoch: () => 1,
        clock: () => DateTime.utc(2026, 12, 3, 11),
      );
      addTearDown(repository.dispose);
      final completed = await repository.complete(owner, sessionId);
      expect(completed, isNotNull);
      final journal = await FishingSyncStore(db)
          .read(owner, fishingSessionEntity, sessionId);
      expect(
        fishingObject(
          fishingObject(jsonDecode(journal!.payload))['session'],
        )['input'],
        fishingObject(value('session')['session'])['input'],
      );
    },
  );

  test(
    'same-version remote edit rejects an already opened local catch form',
    () async {
      final sessionHandler = FishingSyncHandler(db, fishingSessionEntity);
      final eventHandler = FishingSyncHandler(db, fishingEventEntity);
      await sessionHandler.applyRemote(
        SyncChange(
          entity: fishingSessionEntity,
          id: sessionId,
          version: 1,
          deleted: false,
          data: value('session'),
        ),
      );
      await eventHandler.applyRemote(
        SyncChange(
          entity: fishingEventEntity,
          id: eventId,
          version: 1,
          deleted: false,
          data: value('event'),
        ),
      );
      final remote = value('event');
      fishingObject(
        fishingObject(remote['catch_details'])['input'],
      )['quantity'] = 3;
      await eventHandler.applyRemote(
        SyncChange(
          entity: fishingEventEntity,
          id: eventId,
          version: 2,
          deleted: false,
          data: remote,
        ),
      );
      final sessions = FishingSessionRepository(
        db,
        isOwner: (id) => id == owner,
        epoch: () => 1,
      );
      final catches = CatchRepository(
        db,
        sessions: sessions,
        isOwner: (id) => id == owner,
        epoch: () => 1,
        validateNewCatchPhotos: (_, _) async => [],
      );
      addTearDown(sessions.dispose);
      addTearDown(catches.dispose);
      final result = await catches.save(
        owner,
        sessionId,
        eventId,
        input: CatchDetailsInput(quantity: 2),
        baseVersion: 7,
      );
      expect(result.status, CatchSaveStatus.conflict);
      expect(result.details!.input.quantity, 3);
    },
  );

  test(
    'legacy UTC spelling and opaque snapshot survive completion unchanged',
    () async {
      final original = value('empty_object_session');
      final session = fishingObject(original['session']);
      session['started_at'] = '2026-12-03T10:00:00Z';
      fishingObject(session['initial_snapshot'])['captured_at'] =
          '2026-12-03T10:00:00Z';
      final rawInput = jsonEncode(session['input']);
      final rawSnapshot = jsonEncode(session['initial_snapshot']);
      await FishingSyncHandler(db, fishingSessionEntity).applyRemote(
        SyncChange(
          entity: fishingSessionEntity,
          id: sessionId,
          version: 11,
          deleted: false,
          data: original,
        ),
      );
      final repository = FishingSessionRepository(
        db,
        isOwner: (id) => id == owner,
        epoch: () => 1,
        clock: () => DateTime.utc(2026, 12, 3, 11),
      );
      addTearDown(repository.dispose);
      await repository.complete(owner, sessionId);
      final saved = fishingObject(
        jsonDecode((await db.select(db.fishingSessions).get()).single.payload),
      );
      expect(saved['started_at'], '2026-12-03T10:00:00Z');
      expect(jsonEncode(saved['input']), rawInput);
      expect(jsonEncode(saved['initial_snapshot']), rawSnapshot);
    },
  );

  test(
    'completion while active choice is open releases the obsolete choice',
    () async {
      await installFishingWire(
        db,
        owner,
        fishingSessionEntity,
        sessionId,
        value('session'),
      );
      final store = FishingSyncStore(db);
      await store.session(owner, sessionId);
      final handler = FishingSyncHandler(db, fishingSessionEntity);
      await handler.preparePush();
      final op = (await db.select(db.outbox).get()).single;
      final completed = value('session');
      fishingObject(completed['session'])['ended_at'] =
          '2026-12-03T11:00:00.000Z';
      await installFishingWire(
        db,
        owner,
        fishingSessionEntity,
        sessionId,
        completed,
      );
      await store.session(owner, sessionId);
      await handler.onConflict(op, 0, {
        'active_conflict': true,
        'active': {
          'id': '20000000-0000-4000-8000-000000000002',
          'version': 8,
          'session': {
            ...fishingObject(value('session')['session']),
            'id': '20000000-0000-4000-8000-000000000002',
          },
          'completion_evidence': null,
        },
      });
      final row = await store.read(owner, fishingSessionEntity, sessionId);
      expect(row!.conflict, isNull);
      expect(row.dirty, isTrue);
      expect(jsonDecode(row.failureHistory), hasLength(1));
      expect(
        fishingObject(
          fishingObject(jsonDecode(row.payload))['session'],
        )['ended_at'],
        '2026-12-03T11:00:00.000Z',
      );
    },
  );

  test(
    'invalid server versions and foreign active responses never alter journal',
    () async {
      await installFishingWire(
        db,
        owner,
        fishingSessionEntity,
        sessionId,
        value('session'),
      );
      final store = FishingSyncStore(db);
      await store.session(owner, sessionId);
      final handler = FishingSyncHandler(db, fishingSessionEntity);
      await handler.preparePush();
      final op = (await db.select(db.outbox).get()).single;
      await expectLater(
        handler.onApplied(op, 0, value('session')),
        throwsFormatException,
      );
      const cloudId = '20000000-0000-4000-8000-000000000002';
      final foreign = value('session');
      fishingObject(foreign['session'])
        ..['id'] = cloudId
        ..['owner_id'] = '10000000-0000-4000-8000-000000000002';
      await expectLater(
        handler.onConflict(op, 0, {
          'active_conflict': true,
          'active': {'id': cloudId, 'version': 8, ...foreign},
        }),
        throwsFormatException,
      );
      final row = await store.read(owner, fishingSessionEntity, sessionId);
      expect(row!.conflict, isNull);
      expect(row.serverVersion, isNull);
      expect(row.opId, op.opId);
    },
  );
}
