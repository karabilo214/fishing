import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/trips/data/local_trip_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late LocalTripStore store;
  var owner = 'guest';
  final now = DateTime.utc(2026, 12, 2);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    owner = 'guest';
    store = LocalTripStore(db, isOwner: (id) => id == owner);
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
  });
  tearDown(() => db.close());

  Future<void> draft([int version = 1]) async {
    expect(
      await store.saveDraft(
        ownerId: owner,
        id: 'trip',
        payload: {'version': version},
        updatedAt: now,
      ),
      isTrue,
    );
  }

  Future<bool> facts(int generation) => store.saveFacts(
    ownerId: 'guest',
    tripId: 'trip',
    contextKey: 'context',
    requestGeneration: generation,
    expectedDraftPayload: jsonEncode({'version': 1}),
    payload: {'forecast': 'observation'},
    fetchedAt: now,
  );

  test('guest plan and facts are observed from SQLite', () async {
    await draft();
    expect(
      (await store.watchDraft('guest', 'trip').first)?.payload,
      jsonEncode({'version': 1}),
    );
    expect(await facts(store.generation), isTrue);
    expect(
      (await store.watchFacts('guest', 'trip', 'context').first)?.fetchedAt,
      now,
    );
    expect(
      await store.watchFacts('guest', 'trip', 'other-context').first,
      isNull,
    );
  });

  test(
    'late observation cannot repopulate an edited or deleted draft',
    () async {
      await draft();
      final generation = store.generation;
      await draft(2);
      expect(await facts(generation), isFalse);
      await store.deleteDraft('guest', 'trip');
      expect(await facts(generation), isFalse);
      expect(await db.select(db.tripFactSnapshots).get(), isEmpty);
    },
  );

  test(
    'logout and re-entry of the same owner invalidates old request',
    () async {
      await draft();
      final generation = store.generation;
      store
        ..invalidateSession()
        ..invalidateSession();
      expect(await facts(generation), isFalse);
      expect(await facts(store.generation), isTrue);
    },
  );

  test('different owner cannot read or write the old private plan', () async {
    await draft();
    owner = 'another-account';
    expect(await store.watchDraft('guest', 'trip').first, isNull);
    expect(await facts(store.generation), isFalse);
    expect(
      await store.saveDraft(
        ownerId: 'another-account',
        id: 'trip',
        payload: {},
        updatedAt: now,
      ),
      isFalse,
    );
    expect((await db.select(db.tripDrafts).get()).length, 1);
  });
}
