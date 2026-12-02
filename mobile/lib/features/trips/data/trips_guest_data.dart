import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/trips/data/trip_wire.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';

/// Trip drafts move only through the existing explicit guest-data consent.
/// Objective observations are discarded.
/// The new owner requests their own refresh.
class TripsGuestData implements GuestDataHandler {
  const new(this.db);
  final AppDatabase db;

  @override
  Future<void> prepare() async {}

  @override
  Future<bool> hasData() async =>
      (await (db.select(db.tripDrafts)
                ..where((r) => r.ownerId.equals(guestUserId))
                ..limit(1))
              .get())
          .isNotEmpty;

  @override
  Future<void> transferTo(String userId) => db.transaction(() async {
    final rows = await (db.select(
      db.tripDrafts,
    )..where((r) => r.ownerId.equals(guestUserId))).get();
    for (final row in rows) {
      final payload = jsonDecode(row.payload) as Map<String, Object?>;
      payload['owner_id'] = userId;
      await db
          .into(db.tripDrafts)
          .insert(
            row
                .toCompanion(true)
                .copyWith(
                  ownerId: Value(userId),
                  payload: Value(jsonEncode(payload)),
                ),
            mode: InsertMode.insertOrIgnore,
          );
      final draft = TripDraft.fromJson(payload);
      await SyncQueue(db).enqueueUpsert(
        entity: tripEntity,
        recordId: row.id,
        baseVersion: null,
        data: tripWireRecord(draft),
      );
    }
    await discard();
  });

  @override
  Future<void> discard() => db.transaction(() async {
    await (db.delete(
      db.tripFactSnapshots,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.tripDrafts,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
  });
}
