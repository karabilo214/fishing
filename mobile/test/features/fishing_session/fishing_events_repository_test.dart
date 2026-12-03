// Test descriptions identify separate durability and privacy regressions.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_test/flutter_test.dart';

String eventId(int value) =>
    '10000000-0000-4000-8000-${value.toString().padLeft(12, '0')}';
const eventAccountA = '00000000-0000-4000-8000-000000000001';
const eventAccountB = '00000000-0000-4000-8000-000000000002';
void main() {
  late AppDatabase db;
  late FishingSessionRepository repo;
  late String? owner;
  late int epoch;
  late DateTime now;
  late String session;
  Future<void> context(String? id, {String? generation}) async {
    owner = id;
    epoch++;
    await db.transaction(() async {
      await (db.delete(db.syncState)..where(
            (r) => r.key.isIn([
              'account',
              'guest_mode',
              'session_generation',
              'session_ending',
            ]),
          ))
          .go();
      if (id == 'guest') {
        await db
            .into(db.syncState)
            .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
      } else if (id != null) {
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'account',
                value: jsonEncode({'id': id}),
              ),
            );
      }
      if (generation != null) {
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'session_generation',
                value: generation,
              ),
            );
      }
    });
  }

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    now = DateTime.utc(2026, 12, 3, 10);
    epoch = 0;
    owner = null;
    repo = FishingSessionRepository(
      db,
      isOwner: (id) => owner == id,
      epoch: () => epoch,
      clock: () => now,
    );
    await context('guest');
    session = (await repo.startOrResume(
      'guest',
      FishingStartInput(
        placeName: 'Synthetic private place',
        point: const GridPoint(61, 24),
      ),
    ))!.session.id;
  });
  tearDown(() async {
    repo.dispose();
    await db.close();
  });
  test('catch is one atomic event with one bite and one catch mark and stable replay after a point change', () async {
    final bite = (await repo.recordBite(
      'guest',
      session,
      eventId: eventId(1),
    ))!;
    final caught = (await repo.recordCatch(
      'guest',
      session,
      eventId: eventId(2),
    ))!;
    expect(caught.biteContribution, 1);
    expect(caught.catchContribution, 1);
    await repo.changePoint('guest', session, eventId: eventId(3), point: null);
    final replay = (await repo.recordCatch(
      'guest',
      session,
      eventId: eventId(2),
    ))!;
    expect(replay.toJson(), caught.toJson());
    expect(replay.place.point, const GridPoint(61, 24));
    expect(
      await repo.recordBite('guest', session, eventId: eventId(2)),
      isNull,
    );
    final activity = (await repo.watchActivity('guest', session).first)!;
    expect(activity.events, hasLength(3));
    expect(activity.biteMarks, 2);
    expect(activity.catchMarks, 1);
    expect(activity.currentPlace.point, isNull);
    expect(bite.localOrdinal, 1);
    expect(caught.localOrdinal, 2);
    expect(await db.select(db.outbox).get(), isEmpty);
  });
  test('concurrent taps have unique local ordinals while duplicate UUID never counts twice', () async {
    await Future.wait([
      repo.recordCatch('guest', session, eventId: eventId(1)),
      repo.recordCatch('guest', session, eventId: eventId(1)),
      repo.recordBite('guest', session, eventId: eventId(2)),
    ]);
    final rows = (await repo.watchActivity('guest', session).first)!.events;
    expect(rows.map((row) => row.localOrdinal).toList(), [1, 2]);
    expect(rows, hasLength(2));
    expect((await repo.watchActivity('guest', session).first)!.biteMarks, 2);
  });
  test('unknown point is durable before GPS and earlier marks remain frozen unknown after a valid receipt', () async {
    final move = (await repo.changePoint(
      'guest',
      session,
      eventId: eventId(1),
      point: null,
    ))!;
    final before = (await repo.recordBite(
      'guest',
      session,
      eventId: eventId(2),
    ))!;
    expect(before.place.point, isNull);
    expect(before.locationEventId, move.id);
    expect(
      (await db.select(db.fishingEvents).get())
          .where((r) => r.id == move.id)
          .single
          .payload,
      contains('reported_unknown'),
    );
    now = now.add(const Duration(seconds: 10));
    final fixed = (await repo.attachPointFix(
      'guest',
      session,
      move.id,
      baseVersion: move.version,
      point: const GridPoint(62.001, 25.001),
      receivedAt: now,
    ))!;
    expect(fixed.version, 2);
    expect(fixed.occurredAt, move.occurredAt);
    expect(fixed.pointReceivedAt, now);
    expect(fixed.pointSnapshot!.capturedAt, now);
    expect(fixed.place.point, const GridPoint(62, 25));
    final after = (await repo.recordCatch(
      'guest',
      session,
      eventId: eventId(3),
    ))!;
    expect(after.place.point, const GridPoint(62, 25));
    final activity = (await repo.watchActivity('guest', session).first)!;
    expect(
      activity.events.firstWhere((r) => r.id == before.id).toJson(),
      before.toJson(),
    );
    expect(activity.currentPlace.point, const GridPoint(62, 25));
    expect(activity.biteMarks, 2);
    expect(activity.catchMarks, 1);
  });
  test('stale, future and before-mark GPS receipts cannot overwrite current context', () async {
    final old = (await repo.changePoint(
      'guest',
      session,
      eventId: eventId(1),
      point: null,
    ))!;
    final current = (await repo.changePoint(
      'guest',
      session,
      eventId: eventId(2),
      point: null,
    ))!;
    expect(
      await repo.attachPointFix(
        'guest',
        session,
        old.id,
        baseVersion: 1,
        point: const GridPoint(62, 25),
        receivedAt: now,
      ),
      isNull,
    );
    expect(
      await repo.attachPointFix(
        'guest',
        session,
        current.id,
        baseVersion: 2,
        point: const GridPoint(62, 25),
        receivedAt: now,
      ),
      isNull,
    );
    expect(
      await repo.attachPointFix(
        'guest',
        session,
        current.id,
        baseVersion: 1,
        point: const GridPoint(62, 25),
        receivedAt: now.subtract(const Duration(seconds: 1)),
      ),
      isNull,
    );
    expect(
      await repo.attachPointFix(
        'guest',
        session,
        current.id,
        baseVersion: 1,
        point: const GridPoint(62, 25),
        receivedAt: now.add(const Duration(seconds: 1)),
      ),
      isNull,
    );
    expect(
      (await repo.watchActivity('guest', session).first)!.currentPlace.point,
      isNull,
    );
    expect(
      (await repo.attachPointFix(
        'guest',
        session,
        current.id,
        baseVersion: 1,
        point: const GridPoint(62, 25),
        receivedAt: now,
      ))!.version,
      2,
    );
    expect(
      await repo.attachPointFix(
        'guest',
        session,
        current.id,
        baseVersion: 1,
        point: const GridPoint(63, 26),
        receivedAt: now,
      ),
      isNull,
    );
  });
  test(
    'explicit cancellation and restart never resurrect a pending GPS operation',
    () async {
      final move = (await repo.changePoint(
        'guest',
        session,
        eventId: eventId(1),
        point: null,
      ))!;
      repo.cancelPointFix('guest', session, move.id);
      expect(
        await repo.attachPointFix(
          'guest',
          session,
          move.id,
          baseVersion: 1,
          point: const GridPoint(62, 25),
          receivedAt: now,
        ),
        isNull,
      );
      final another = (await repo.changePoint(
        'guest',
        session,
        eventId: eventId(2),
        point: null,
      ))!;
      final fresh = FishingSessionRepository(
        db,
        isOwner: (id) => owner == id,
        epoch: () => epoch,
        clock: () => now,
      );
      addTearDown(fresh.dispose);
      expect(
        (await fresh.changePoint(
          'guest',
          session,
          eventId: another.id,
          point: null,
        ))!.toJson(),
        another.toJson(),
      );
      expect(
        await fresh.attachPointFix(
          'guest',
          session,
          another.id,
          baseVersion: 1,
          point: const GridPoint(62, 25),
          receivedAt: now,
        ),
        isNull,
      );
    },
  );
  test('undo targets its UUID and catch undo atomically removes both contributions', () async {
    final bite = (await repo.recordBite(
      'guest',
      session,
      eventId: eventId(1),
    ))!;
    final caught = (await repo.recordCatch(
      'guest',
      session,
      eventId: eventId(2),
    ))!;
    expect(
      await repo.cancelEvent('guest', session, caught.id, baseVersion: 2),
      isFalse,
    );
    expect(
      await repo.cancelEvent('guest', session, caught.id, baseVersion: 1),
      isTrue,
    );
    final activity = (await repo.watchActivity('guest', session).first)!;
    expect(activity.events.where((event) => !event.deleted).single.id, bite.id);
    expect(
      activity.events.where((event) => event.deleted).single.id,
      caught.id,
    );
    expect(activity.biteMarks, 1);
    expect(activity.catchMarks, 0);
    final replay = (await repo.recordCatch(
      'guest',
      session,
      eventId: caught.id,
    ))!;
    expect(replay.deleted, isTrue);
    expect(replay.version, 2);
    expect((await repo.watchActivity('guest', session).first)!.catchMarks, 0);
  });
  test('undo point cannot move historical event context or reenable its late GPS fix', () async {
    final move = (await repo.changePoint(
      'guest',
      session,
      eventId: eventId(1),
      point: null,
    ))!;
    final bite = (await repo.recordBite(
      'guest',
      session,
      eventId: eventId(2),
    ))!;
    expect(
      await repo.cancelEvent('guest', session, move.id, baseVersion: 1),
      isTrue,
    );
    final activity = (await repo.watchActivity('guest', session).first)!;
    expect(activity.currentPlace.point, const GridPoint(61, 24));
    expect(
      activity.events.firstWhere((event) => event.id == bite.id).toJson(),
      bite.toJson(),
    );
    expect(
      activity.events.firstWhere((event) => event.id == bite.id).place.point,
      isNull,
    );
    expect(
      await repo.attachPointFix(
        'guest',
        session,
        move.id,
        baseVersion: 1,
        point: const GridPoint(62, 25),
        receivedAt: now,
      ),
      isNull,
    );
  });
  test('completion forbids new marks and late GPS but durable UUID replay still reads the saved mark', () async {
    final catchEvent = (await repo.recordCatch(
      'guest',
      session,
      eventId: eventId(1),
    ))!;
    final move = (await repo.changePoint(
      'guest',
      session,
      eventId: eventId(2),
      point: null,
    ))!;
    now = now.add(const Duration(minutes: 1));
    await repo.complete('guest', session);
    expect(
      await repo.recordBite('guest', session, eventId: eventId(3)),
      isNull,
    );
    expect(
      await repo.changePoint(
        'guest',
        session,
        eventId: eventId(4),
        point: null,
      ),
      isNull,
    );
    expect(
      await repo.attachPointFix(
        'guest',
        session,
        move.id,
        baseVersion: 1,
        point: const GridPoint(62, 25),
        receivedAt: now,
      ),
      isNull,
    );
    expect(
      (await repo.recordCatch(
        'guest',
        session,
        eventId: catchEvent.id,
      ))!.toJson(),
      catchEvent.toJson(),
    );
  });
  test('owner switch, same-owner ABA and persistent generation invalidate old point receipts', () async {
    await context(eventAccountA, generation: 'A1');
    session = (await repo.startOrResume(
      eventAccountA,
      FishingStartInput(placeName: 'A private'),
    ))!.session.id;
    final move = (await repo.changePoint(
      eventAccountA,
      session,
      eventId: eventId(1),
      point: null,
    ))!;
    await db
        .into(db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(key: 'session_generation', value: 'A2'),
        );
    expect(
      await repo.attachPointFix(
        eventAccountA,
        session,
        move.id,
        baseVersion: 1,
        point: const GridPoint(62, 25),
        receivedAt: now,
      ),
      isNull,
    );
    final next = (await repo.changePoint(
      eventAccountA,
      session,
      eventId: eventId(2),
      point: null,
    ))!;
    await context(eventAccountB, generation: 'B1');
    expect(await repo.watchActivity(eventAccountA, session).first, isNull);
    await context(eventAccountA, generation: 'A3');
    expect(
      await repo.attachPointFix(
        eventAccountA,
        session,
        next.id,
        baseVersion: 1,
        point: const GridPoint(62, 25),
        receivedAt: now,
      ),
      isNull,
    );
    expect(
      (await repo.watchActivity(eventAccountA, session).first)!
          .currentPlace
          .point,
      isNull,
    );
  });
  test('events are retained on logout but hidden from another owner and transferred with guest parent records only after consent', () async {
    final move = (await repo.changePoint(
      'guest',
      session,
      eventId: eventId(1),
      point: null,
    ))!;
    final caught = (await repo.recordCatch(
      'guest',
      session,
      eventId: eventId(2),
    ))!;
    await context(eventAccountA, generation: 'A');
    final account = (await repo.startOrResume(
      eventAccountA,
      FishingStartInput(placeName: 'Account'),
    ))!.session;
    await repo.recordBite(eventAccountA, account.id, eventId: eventId(3));
    final handler = FishingSessionsGuestData(
      db,
      clock: () => now.add(const Duration(minutes: 1)),
    );
    await handler.transferTo(eventAccountA, keepActiveSessionId: session);
    final activity = (await repo.watchActivity(eventAccountA, session).first)!;
    expect(activity.biteMarks, 1);
    expect(activity.catchMarks, 1);
    expect(
      activity.events.singleWhere((r) => r.id == caught.id).place.toJson(),
      caught.place.toJson(),
    );
    expect(
      activity.events
          .singleWhere((r) => r.id == move.id)
          .pointSnapshot!
          .toJson(),
      move.pointSnapshot!.toJson(),
    );
    expect(
      activity.events.every(
        (r) => r.ownerId == eventAccountA && r.version == 2,
      ),
      isTrue,
    );
    expect(await db.select(db.outbox).get(), isEmpty);
    await context(null);
    await db.clearAll();
    expect(await db.select(db.fishingEvents).get(), hasLength(3));
    await context(eventAccountB);
    expect(await repo.watchActivity(eventAccountA, session).first, isNull);
    await context(eventAccountA);
    expect(
      (await repo.watchActivity(eventAccountA, session).first)!.catchMarks,
      1,
    );
  });
  test('explicit guest discard deletes only its event children and preserves account children', () async {
    await repo.recordBite('guest', session, eventId: eventId(1));
    await context(eventAccountA);
    final account = (await repo.startOrResume(
      eventAccountA,
      FishingStartInput(placeName: 'Account'),
    ))!.session;
    await repo.recordCatch(eventAccountA, account.id, eventId: eventId(2));
    await FishingSessionsGuestData(db).discard();
    expect(
      (await db.select(db.fishingEvents).get()).single.ownerId,
      eventAccountA,
    );
    expect(
      (await repo.watchActivity(eventAccountA, account.id).first)!.catchMarks,
      1,
    );
  });
  test('corrupted child rows fail closed instead of manufacturing an old current point', () async {
    final move = (await repo.changePoint(
      'guest',
      session,
      eventId: eventId(1),
      point: null,
    ))!;
    await (db.update(db.fishingEvents)..where((r) => r.id.equals(move.id)))
        .write(const FishingEventsCompanion(version: Value(9)));
    expect(await repo.watchActivity('guest', session).first, isNull);
    expect(
      await repo.recordBite('guest', session, eventId: eventId(2)),
      isNull,
    );
  });
  test('clock rollback cannot put session completion or a new mark before recorded event context', () async {
    now = now.add(const Duration(minutes: 2));
    await repo.changePoint('guest', session, eventId: eventId(1), point: null);
    now = now.subtract(const Duration(minutes: 1));
    expect(
      await repo.recordBite('guest', session, eventId: eventId(2)),
      isNull,
    );
    expect(await repo.complete('guest', session), isNull);
    expect((await repo.watchActive('guest').first)!.id, session);
  });
  test('SQLite preserves device ordinals and rejects duplicate IDs and orphan parents', () async {
    await repo.recordBite('guest', session, eventId: eventId(1));
    final row = (await db.select(db.fishingEvents).get()).single;
    await db
        .into(db.fishingEvents)
        .insert(
          row
              .toCompanion(true)
              .copyWith(
                id: Value(eventId(2)),
                payload: Value(
                  jsonEncode({
                    ...jsonDecode(row.payload) as Map<String, Object?>,
                    'id': eventId(2),
                  }),
                ),
              ),
        );
    await expectLater(
      db.into(db.fishingEvents).insert(row.toCompanion(true)),
      throwsException,
    );
    await expectLater(
      db
          .into(db.fishingEvents)
          .insert(
            row
                .toCompanion(true)
                .copyWith(
                  id: Value(eventId(3)),
                  sessionId: Value(eventId(99)),
                  localOrdinal: const Value(2),
                ),
          ),
      throwsException,
    );
    expect(await db.select(db.fishingEvents).get(), hasLength(2));
  });
  test('mounted session and activity streams react to event insert fix and cancellation', () async {
    final sessionsReady = Completer<void>();
    final sessionSub = repo.watchAll('guest').listen((_) {
      if (!sessionsReady.isCompleted) {
        sessionsReady.complete();
      }
    });
    await sessionsReady.future;
    final changes = StreamController<FishingSessionActivity?>.broadcast();
    final activityReady = Completer<void>();
    final activitySub = repo.watchActivity('guest', session).listen((value) {
      changes.add(value);
      if (!activityReady.isCompleted) {
        activityReady.complete();
      }
    });
    await activityReady.future;
    Future<FishingSessionActivity?> next(
      bool Function(FishingSessionActivity) test,
    ) => changes.stream
        .firstWhere((value) => value != null && test(value))
        .timeout(const Duration(seconds: 1));
    try {
      final bite = next((value) => value.biteMarks == 1);
      await repo.recordBite('guest', session, eventId: eventId(1));
      expect((await bite)!.catchMarks, 0);
      final caught = next(
        (value) => value.biteMarks == 2 && value.catchMarks == 1,
      );
      await repo.recordCatch('guest', session, eventId: eventId(2));
      await caught;
      final moved = next(
        (value) => value.currentPlace.source == 'reported_unknown',
      );
      final move = (await repo.changePoint(
        'guest',
        session,
        eventId: eventId(3),
        point: null,
      ))!;
      await moved;
      final fixed = next(
        (value) => value.currentPlace.point == const GridPoint(62, 25),
      );
      await repo.attachPointFix(
        'guest',
        session,
        move.id,
        baseVersion: 1,
        point: const GridPoint(62, 25),
        receivedAt: now,
      );
      await fixed;
      final undone = next(
        (value) =>
            value.catchMarks == 0 && value.events.any((event) => event.deleted),
      );
      await repo.cancelEvent('guest', session, eventId(2), baseVersion: 1);
      expect((await undone)!.biteMarks, 1);
    } finally {
      await activitySub.cancel();
      await sessionSub.cancel();
      await changes.close();
    }
  });
  for (final withFix in [false, true]) {
    test(
      'guest conflict merge rolls back if loser event time exceeds completion ($withFix)',
      () async {
        final guestSession = session;
        final start = now;
        await context(eventAccountA, generation: 'A');
        final account = (await repo.startOrResume(
          eventAccountA,
          FishingStartInput(placeName: 'Account loser'),
        ))!.session;
        if (withFix) {
          final move = (await repo.changePoint(
            eventAccountA,
            account.id,
            eventId: eventId(1),
            point: null,
          ))!;
          now = start.add(const Duration(minutes: 2));
          await repo.attachPointFix(
            eventAccountA,
            account.id,
            move.id,
            baseVersion: 1,
            point: const GridPoint(62, 25),
            receivedAt: now,
          );
        } else {
          now = start.add(const Duration(minutes: 2));
          await repo.recordCatch(
            eventAccountA,
            account.id,
            eventId: eventId(1),
          );
        }
        final beforeSessions = await (db.select(
          db.fishingSessions,
        )..orderBy([(row) => OrderingTerm.asc(row.id)])).get();
        final beforeEvents = await db.select(db.fishingEvents).get();
        now = start.add(const Duration(minutes: 1));
        final handler = FishingSessionsGuestData(db, clock: () => now);
        await expectLater(
          handler.transferTo(eventAccountA, keepActiveSessionId: guestSession),
          throwsA(isA<FishingTransferConflictException>()),
        );
        final afterSessions = await (db.select(
          db.fishingSessions,
        )..orderBy([(row) => OrderingTerm.asc(row.id)])).get();
        expect(
          afterSessions.map((row) => row.toJson()).toList(),
          beforeSessions.map((row) => row.toJson()).toList(),
        );
        expect(
          (await db.select(db.fishingEvents).get())
              .map((row) => row.toJson())
              .toList(),
          beforeEvents.map((row) => row.toJson()).toList(),
        );
      },
    );
  }
  test(
    'bait change is an idempotent zero-contribution mark with frozen context',
    () async {
      final bait = (await repo.recordBaitChange(
        'guest',
        session,
        eventId: eventId(1),
      ))!;
      expect(bait.type, FishingEventType.baitChange);
      expect(bait.biteContribution, 0);
      expect(bait.catchContribution, 0);
      await repo.changePoint(
        'guest',
        session,
        eventId: eventId(2),
        point: null,
      );
      expect(
        (await repo.recordBaitChange(
          'guest',
          session,
          eventId: bait.id,
        ))!.toJson(),
        bait.toJson(),
      );
      expect(
        await repo.cancelEvent('guest', session, bait.id, baseVersion: 1),
        isTrue,
      );
      final activity = (await repo.watchActivity('guest', session).first)!;
      expect(activity.biteMarks, 0);
      expect(activity.catchMarks, 0);
      expect(activity.events.first.deleted, isTrue);
    },
  );
}
