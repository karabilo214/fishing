import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';

/// A guest's favourite waterbodies, moved to the account with consent.
class FavoritesGuestData implements GuestDataHandler {
  const new(this._db);

  final AppDatabase _db;

  @override
  Future<void> prepare() async {}

  @override
  Future<bool> hasData() async => (await (_db.select(
    _db.favoriteWaterbodies,
  )..where((f) => f.userId.equals(guestUserId))).get()).isNotEmpty;

  @override
  Future<void> transferTo(String userId) => _db.transaction(() async {
    final t = _db.favoriteWaterbodies;
    final rows = await (_db.select(
      t,
    )..where((f) => f.userId.equals(guestUserId))).get();
    for (final row in rows) {
      await _db
          .into(t)
          .insertOnConflictUpdate(
            row.toCompanion(true).copyWith(userId: Value(userId)),
          );
      await SyncQueue(_db).enqueueUpsert(
        entity: favoriteEntity,
        recordId: row.waterbodyId,
        baseVersion: null,
        data: {'favorite': true},
      );
    }
    await discard();
  });

  @override
  Future<void> discard() => (_db.delete(
    _db.favoriteWaterbodies,
  )..where((f) => f.userId.equals(guestUserId))).go();
}
