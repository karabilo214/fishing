import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/trips/data/local_trip_store.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = '00000000-0000-4000-8000-000000000001';
  const id = '00000000-0000-4000-8000-000000000002';
  late AppDatabase db;
  late LocalTripStore store;
  late TripsRepository repository;
  late TripDraft initial;
  final now = DateTime.utc(2026, 12, 2);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalTripStore(db, isOwner: (value) => value == owner);
    repository = TripsRepository(store);
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': owner}),
          ),
        );
    initial = TripDraft(id: id, ownerId: owner, createdAt: now, updatedAt: now);
    await db
        .into(db.tripDrafts)
        .insert(
          TripDraftsCompanion.insert(
            ownerId: owner,
            id: id,
            payload: jsonEncode(initial.toJson()),
            updatedAt: now,
            version: const Value(7),
          ),
        );
  });
  tearDown(() => db.close());

  test(
    'a field edit uses the latest draft and queues only its own changed field',
    () async {
      final remote = initial.copyWith(
        destination: TripPlace(
          point: TripGeoPoint(60, 25),
          timezoneId: 'Europe/Helsinki',
        ),
      );
      await (db.update(db.tripDrafts)..where((r) => r.id.equals(id))).write(
        TripDraftsCompanion(payload: Value(jsonEncode(remote.toJson()))),
      );
      expect(
        await repository.update(
          owner,
          id,
          (latest) => latest.copyWith(
            plannedTravelSeconds: 3600,
            updatedAt: now.add(const Duration(seconds: 1)),
          ),
        ),
        isTrue,
      );
      final saved = (await repository.watch(owner, id).first)!;
      expect(saved.destination!.point, TripGeoPoint(60, 25));
      expect(saved.plannedTravelSeconds, 3600);
      final operation = await db.select(db.outbox).getSingle();
      expect(operation.baseVersion, 7);
      expect((jsonDecode(operation.data) as Map<String, Object?>)['draft'], {
        'planned_travel_seconds': 3600,
      });
      expect((await db.select(db.tripDrafts).getSingle()).version, 7);
    },
  );

  test(
    'an edit after deletion does not recreate the draft or queue an upsert',
    () async {
      await repository.delete(owner, id);
      var called = false;
      expect(
        await repository.update(owner, id, (latest) {
          called = true;
          return latest.copyWith(plannedTravelSeconds: 10);
        }),
        isFalse,
      );
      expect(called, isFalse);
      expect(await db.select(db.tripDrafts).get(), isEmpty);
      expect(
        (jsonDecode((await db.select(db.outbox).getSingle()).data)
            as Map<String, Object?>)['deleted'],
        isTrue,
      );
    },
  );

  test(
    'an external deletion cannot interleave between edit read and write',
    () async {
      final outside = Zone.current;
      late Future<void> deleting;
      expect(
        await repository.update(owner, id, (latest) {
          deleting = outside.run(() => repository.delete(owner, id));
          return latest.copyWith(plannedTravelSeconds: 10);
        }),
        isTrue,
      );
      await deleting;
      expect(await repository.watch(owner, id).first, isNull);
      expect(
        (jsonDecode((await db.select(db.outbox).getSingle()).data)
            as Map<String, Object?>)['deleted'],
        isTrue,
      );
    },
  );

  test(
    'session invalidation during a change cancels its draft and outbox write',
    () async {
      expect(
        await repository.update(owner, id, (latest) {
          store.invalidateSession();
          return latest.copyWith(plannedTravelSeconds: 10);
        }),
        isFalse,
      );
      expect(
        (await repository.watch(owner, id).first)!.plannedTravelSeconds,
        isNull,
      );
      expect(await db.select(db.outbox).get(), isEmpty);
    },
  );
}
