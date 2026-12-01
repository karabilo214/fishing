import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';

/// Observations stay local after an explicitly consented transfer.
class ActivityGuestData implements GuestDataHandler {
  const new(this.db);
  final AppDatabase db;
  @override
  Future<void> prepare() async {}
  @override
  Future<bool> hasData() async => (await (db.select(
    db.activityChecks,
  )..where((r) => r.ownerId.equals(guestUserId))).get()).isNotEmpty;
  @override
  Future<void> transferTo(String userId) async {
    await (db.update(db.activityChecks)
          ..where((r) => r.ownerId.equals(guestUserId)))
        .write(ActivityChecksCompanion(ownerId: Value(userId)));
  }

  @override
  Future<void> discard() async {
    await (db.delete(
      db.activityChecks,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
  }
}
