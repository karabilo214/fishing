import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_handler.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_store.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_wire.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late Map<String, Object?> fixture;
  late String owner;
  late String id;
  late FishingSessionRepository repo;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    fixture = fishingObject(
      jsonDecode(
        File('../backend/tests/Fixtures/fishing-sync-v1.json')
            .readAsStringSync(),
      ),
    );
    owner = fixture['owner_id']! as String;
    id = fixture['session_id']! as String;
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': owner}),
          ),
        );
    repo = FishingSessionRepository(
      db,
      isOwner: (value) => value == owner,
      epoch: () => 1,
    );
    await installFishingWire(
      db,
      owner,
      fishingSessionEntity,
      id,
      fishingObject(fixture['session']),
    );
  });
  tearDown(() async {
    repo.dispose();
    await db.close();
  });
  test(
    'local deletion retains payload and queues tombstone across reopening',
    () async {
      final before = await db.select(db.fishingSessions).getSingle();
      expect(await repo.deleteSession(owner, id), isTrue);
      final after = await db.select(db.fishingSessions).getSingle();
      expect(after.payload, before.payload);
      expect(after.status, 'deleted');
      expect(await repo.watchAll(owner).first, isEmpty);
      expect(await repo.watchActive(owner).first, isNull);
      expect(await repo.watchById(owner, id).first, isNull);
      expect(
        fishingObject(
          jsonDecode(
            (await FishingSyncStore(
              db,
            ).read(owner, fishingSessionEntity, id))!.payload,
          ),
        )['deleted'],
        isTrue,
      );
      final handler = FishingSyncHandler(db, fishingSessionEntity);
      await handler.preparePush();
      final operation = await db.select(db.outbox).getSingle();
      expect(fishingObject(jsonDecode(operation.data))['deleted'], isTrue);
      expect(await handler.canPush(operation), isTrue);
      expect(await repo.deleteSession('another-owner', id), isFalse);
    },
  );
  test(
    'server deletion hides a dirty local copy and retains both variants',
    () async {
      final store = FishingSyncStore(db);
      await store.session(owner, id);
      final wire = {...fishingObject(fixture['session']), 'deleted': true};
      final handler = FishingSyncHandler(db, fishingSessionEntity);
      await handler.applyRemote(
        SyncChange(
          entity: fishingSessionEntity,
          id: id,
          version: 2,
          deleted: true,
          data: wire,
        ),
      );
      expect(await repo.watchAll(owner).first, isEmpty);
      final record = (await store.read(owner, fishingSessionEntity, id))!;
      expect(record.dirty, isFalse);
      expect(record.failureHistory, contains('session_deleted'));
      expect(
        await installFishingWire(
          db,
          owner,
          fishingSessionEntity,
          id,
          fishingObject(fixture['session']),
        ),
        isTrue,
      );
      expect(await repo.watchAll(owner).first, isEmpty);
    },
  );
}
