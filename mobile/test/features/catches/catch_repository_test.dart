// Descriptions identify independent durability/privacy cases.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:flutter_test/flutter_test.dart';

String key(int n) => '10000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
void main() {
  late AppDatabase db;
  late FishingSessionRepository sessions;
  late CatchRepository repo;
  late DateTime now;
  late String owner;
  late int epoch;
  late String session;
  var reject = false;
  var switchOwner = false;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    now = DateTime.utc(2026, 12, 3, 10);
    owner = 'guest';
    epoch = 0;
    reject = false;
    switchOwner = false;
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    sessions = FishingSessionRepository(
      db,
      isOwner: (o) => o == owner,
      epoch: () => epoch,
      clock: () => now,
    );
    repo = CatchRepository(
      db,
      sessions: sessions,
      isOwner: (o) => o == owner,
      epoch: () => epoch,
      clock: () => now,
      validateNewCatchPhotos: (o, ids) async {
        if (switchOwner) {
          epoch++;
          owner = key(99);
        }
        if (reject) throw const FormatException('Unavailable photo.');
        return [
          for (final id in ids)
            CatchPhotoBinding(
              mediaId: id,
              localProcessedSha256: List.filled(64, 'a').join(),
            ),
        ];
      },
    );
    session = (await sessions.startOrResume(
      'guest',
      FishingStartInput(placeName: 'Synthetic place'),
    ))!.session.id;
  });
  tearDown(() async {
    repo.dispose();
    sessions.dispose();
    await db.close();
  });
  test('quantity alone valid; supplied outcomes sum must match; unknown quantity not inferred', () {
    expect(CatchDetailsInput(quantity: 3).quantity, 3);
    expect(
      () => CatchDetailsInput(
        quantity: 3,
        outcomes: CatchOutcomes(retained: 1, released: 1, unknown: 0),
      ),
      throwsFormatException,
    );
    expect(
      CatchDetailsInput(
        outcomes: CatchOutcomes(retained: 1, released: 0, unknown: 0),
      ).quantity,
      isNull,
    );
  });
  test(
    'atomic new save exact replay and stale CAS never double count',
    () async {
      final input = CatchDetailsInput(quantity: 3);
      final saved = await repo.save(
        owner,
        session,
        key(1),
        input: input,
        baseVersion: null,
        createEvent: true,
      );
      expect(saved.saved, isTrue);
      final replay = await repo.save(
        owner,
        session,
        key(1),
        input: input,
        baseVersion: null,
        createEvent: true,
      );
      expect(replay.details!.version, 1);
      expect(
        (await sessions.watchActivity(owner, session).first)!.catchMarks,
        1,
      );
      expect(
        (await repo.save(
          owner,
          session,
          key(1),
          input: CatchDetailsInput(quantity: 5),
          baseVersion: null,
        )).status,
        CatchSaveStatus.conflict,
      );
      expect((await repo.read(owner, key(1)))!.input.quantity, 3);
    },
  );
  test('quick mark detail does not count twice and completed delete works without details', () async {
    await sessions.recordCatch(owner, session, eventId: key(1));
    await sessions.recordCatch(owner, session, eventId: key(2));
    expect(
      (await repo.save(
        owner,
        session,
        key(1),
        input: CatchDetailsInput(),
        baseVersion: null,
      )).saved,
      isTrue,
    );
    await sessions.complete(owner, session);
    expect(
      (await repo.delete(owner, session, key(2), baseVersion: null)).saved,
      isTrue,
    );
    expect((await sessions.watchActivity(owner, session).first)!.catchMarks, 1);
  });
  test('historical save preserves endedAt and unknown caughtAt and explicit origin', () async {
    await sessions.complete(owner, session);
    final ended = (await sessions.watchById(owner, session).first)!.endedAt;
    now = now.add(const Duration(hours: 1));
    final saved = await repo.save(
      owner,
      session,
      key(1),
      input: CatchDetailsInput(groupTotalWeightKg: 2),
      baseVersion: null,
      createEvent: true,
    );
    expect(saved.saved, isTrue);
    expect(saved.details!.input.caughtAt, isNull);
    final event =
        (await sessions.watchActivity(owner, session).first)!.events.single;
    expect(event.lateEntry, isTrue);
    expect(event.origin, 'catch_details');
    expect(event.place.point, isNull);
    expect((await sessions.watchById(owner, session).first)!.endedAt, ended);
    expect(
      (await repo.delete(owner, session, key(1), baseVersion: 1)).saved,
      isTrue,
    );
    expect((await sessions.watchActivity(owner, session).first)!.catchMarks, 0);
  });
  test('photo failure and owner switch rollback whole new catch', () async {
    reject = true;
    expect(
      (await repo.save(
        owner,
        session,
        key(1),
        input: CatchDetailsInput(photoIds: [key(10)]),
        baseVersion: null,
        createEvent: true,
      )).status,
      CatchSaveStatus.referencesUnavailable,
    );
    expect(await db.select(db.fishingEvents).get(), isEmpty);
    reject = false;
    switchOwner = true;
    expect(
      (await repo.save(
        'guest',
        session,
        key(1),
        input: CatchDetailsInput(photoIds: [key(10)]),
        baseVersion: null,
        createEvent: true,
      )).status,
      CatchSaveStatus.unavailable,
    );
    expect(await db.select(db.fishingEvents).get(), isEmpty);
  });
  test('unchanged missing photo permits actual edit; explicit card deletion removes refs only', () async {
    expect(
      (await repo.save(
        owner,
        session,
        key(1),
        input: CatchDetailsInput(photoIds: [key(10)]),
        baseVersion: null,
        createEvent: true,
      )).saved,
      isTrue,
    );
    reject = true;
    expect(
      (await repo.save(
        owner,
        session,
        key(1),
        input: CatchDetailsInput(photoIds: [key(10)], groupTotalWeightKg: 4),
        baseVersion: 1,
      )).saved,
      isTrue,
    );
    expect(await db.select(db.catchPhotoLinks).get(), hasLength(1));
    expect(
      (await repo.delete(owner, session, key(1), baseVersion: 2)).saved,
      isTrue,
    );
    expect(await db.select(db.catchPhotoLinks).get(), isEmpty);
  });
  test(
    'active quick undo tombstones detail and links without deleting photo data',
    () async {
      await repo.save(
        owner,
        session,
        key(1),
        input: CatchDetailsInput(photoIds: [key(10)]),
        baseVersion: null,
        createEvent: true,
      );
      expect(
        await sessions.cancelEvent(owner, session, key(1), baseVersion: 1),
        isTrue,
      );
      expect((await repo.read(owner, key(1)))!.deleted, isTrue);
      expect(await db.select(db.catchPhotoLinks).get(), isEmpty);
      expect(
        (await sessions.watchActivity(owner, session).first)!.catchMarks,
        0,
      );
      expect(
        (await db.select(db.catchDetails).get()).single.payload,
        contains(key(10)),
      );
    },
  );
  test('clock rollback rejects historical creation and detail update/delete atomically', () async {
    final start = now;
    now = now.add(const Duration(minutes: 10));
    await sessions.complete(owner, session);
    now = start.add(const Duration(minutes: 5));
    expect(
      (await repo.save(
        owner,
        session,
        key(1),
        input: CatchDetailsInput(),
        baseVersion: null,
        createEvent: true,
      )).status,
      CatchSaveStatus.unavailable,
    );
    expect(await db.select(db.fishingEvents).get(), isEmpty);
    now = start.add(const Duration(minutes: 20));
    await repo.save(
      owner,
      session,
      key(1),
      input: CatchDetailsInput(),
      baseVersion: null,
      createEvent: true,
    );
    now = start.add(const Duration(minutes: 15));
    expect(
      (await repo.save(
        owner,
        session,
        key(1),
        input: CatchDetailsInput(quantity: 2),
        baseVersion: 1,
      )).status,
      CatchSaveStatus.unavailable,
    );
    expect(
      (await repo.delete(owner, session, key(1), baseVersion: 1)).status,
      CatchSaveStatus.unavailable,
    );
    expect((await repo.read(owner, key(1)))!.version, 1);
    expect((await sessions.watchActivity(owner, session).first)!.catchMarks, 1);
  });
  test('historical archived tackle allowed; old missing link preserved but foreign new link rejected', () async {
    final data = {
      'id': key(20),
      'owner_id': owner,
      'category': 'lures',
      'name': 'Synthetic lure',
      'quantity': 0,
      'available': false,
      'archived': true,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    };
    await db
        .into(db.tackleItems)
        .insert(
          TackleItemsCompanion.insert(
            updatedAt: now,
            ownerId: owner,
            id: key(20),
            payload: jsonEncode(data),
          ),
        );
    expect(
      (await repo.save(
        owner,
        session,
        key(1),
        input: CatchDetailsInput(tackleIds: [key(20)]),
        baseVersion: null,
        createEvent: true,
      )).saved,
      isTrue,
    );
    await db.delete(db.tackleItems).go();
    final edit = await repo.save(
      owner,
      session,
      key(1),
      input: CatchDetailsInput(tackleIds: [key(20)], quantity: 2),
      baseVersion: 1,
    );
    expect(edit.saved, isTrue);
    expect(edit.details!.tackleSnapshots.single['name'], 'Synthetic lure');
    expect(
      (await repo.save(
        owner,
        session,
        key(2),
        input: CatchDetailsInput(tackleIds: [key(21)]),
        baseVersion: null,
        createEvent: true,
      )).status,
      CatchSaveStatus.referencesUnavailable,
    );
    expect(await db.select(db.fishingEvents).get(), hasLength(1));
  });
  test('guest children and gate token transfer; logout retains only private inaccessible records', () async {
    await repo.save(
      owner,
      session,
      key(1),
      input: CatchDetailsInput(photoIds: [key(10)]),
      baseVersion: null,
      createEvent: true,
    );
    await db
        .into(db.mediaDeletionGuards)
        .insert(
          MediaDeletionGuardsCompanion.insert(
            ownerId: 'guest',
            mediaId: key(11),
            token: 'stable-token',
            createdAt: now,
          ),
        );
    final account = key(99);
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': account}),
          ),
        );
    await FishingSessionsGuestData(db).transferTo(account);
    expect((await db.select(db.catchDetails).get()).single.ownerId, account);
    expect((await db.select(db.catchPhotoLinks).get()).single.ownerId, account);
    expect(
      (await db.select(db.mediaDeletionGuards).get()).single.token,
      'stable-token',
    );
    owner = account;
    epoch++;
    expect((await repo.read(account, key(1)))!.version, 2);
    await db.clearAll();
    expect(await repo.read(account, key(1)), isNull);
    expect(await db.select(db.catchDetails).get(), hasLength(1));
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': account}),
          ),
        );
    expect(await repo.read(account, key(1)), isNotNull);
  });
}
