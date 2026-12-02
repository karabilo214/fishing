import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/trips/data/trips_guest_data.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late TripsGuestData handler;
  final now = DateTime.utc(2026, 12, 2);
  const id = '00000000-0000-4000-8000-000000000001';
  const account = '00000000-0000-4000-8000-000000000002';
  final plan = TripDraft(
    id: id,
    ownerId: 'guest',
    createdAt: now,
    updatedAt: now,
    departureDate: TripLocalDate(2026, 12, 3),
  );
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    handler = TripsGuestData(db);
  });
  tearDown(() => db.close());

  Future<void> seed() async {
    await db
        .into(db.tripDrafts)
        .insert(
          TripDraftsCompanion.insert(
            ownerId: 'guest',
            id: id,
            payload: jsonEncode(plan.toJson()),
            updatedAt: now,
          ),
        );
    await db
        .into(db.tripFactSnapshots)
        .insert(
          TripFactSnapshotsCompanion.insert(
            ownerId: 'guest',
            tripId: id,
            contextKey: 'context',
            payload: '{}',
            fetchedAt: now,
          ),
        );
  }

  test('consent transfers intent and removes guest observations', () async {
    expect(await handler.hasData(), isFalse);
    await seed();
    expect(await handler.hasData(), isTrue);
    await handler.transferTo(account);
    final row = await db.select(db.tripDrafts).getSingle();
    expect(row.ownerId, account);
    expect(jsonDecode(row.payload), plan.withOwner(account).toJson());
    expect(await db.select(db.tripFactSnapshots).get(), isEmpty);
    expect((await db.select(db.outbox).get()).single.entity, 'trip_draft');
    expect(await handler.hasData(), isFalse);
  });

  test('declining consent removes both intent and observations', () async {
    await seed();
    await handler.discard();
    expect(await db.select(db.tripDrafts).get(), isEmpty);
    expect(await db.select(db.tripFactSnapshots).get(), isEmpty);
  });
}
