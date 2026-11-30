import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';

/// Favourite waterbodies of the signed-in account. The record id is the
/// waterbody id; a tombstone removes the local row.
class FavoriteSyncHandler implements SyncEntityHandler {
  const new(this._db);

  final AppDatabase _db;

  @override
  String get entity => favoriteEntity;

  @override
  Future<void> applyRemote(SyncChange change) =>
      _store(change.id, change.version, change.deleted ? null : change.data);

  @override
  Future<void> onApplied(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) => _store(op.recordId, version, record);

  /// The server never reports a conflict for a set; keep its state if it does.
  @override
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) async {
    await _store(op.recordId, version, record);
    return outboxData(op);
  }

  Future<void> _store(
    String waterbodyId,
    int version,
    Map<String, Object?>? data,
  ) async {
    final userId = await _accountId();
    if (userId == null) {
      return;
    }
    final t = _db.favoriteWaterbodies;
    if (data == null || data['favorite'] != true) {
      await (_db.delete(t)..where(
            (f) => f.userId.equals(userId) & f.waterbodyId.equals(waterbodyId),
          ))
          .go();
      return;
    }
    final added = DateTime.tryParse(data['added_at'] as String? ?? '');
    await _db
        .into(t)
        .insertOnConflictUpdate(
          FavoriteWaterbodiesCompanion.insert(
            userId: userId,
            waterbodyId: waterbodyId,
            name: Value(data['name'] as String?),
            latitude: Value((data['latitude'] as num?)?.toDouble()),
            longitude: Value((data['longitude'] as num?)?.toDouble()),
            addedAt: added ?? DateTime.now(),
            version: Value(version),
          ),
        );
  }

  Future<String?> _accountId() async {
    final row = await (_db.select(
      _db.syncState,
    )..where((s) => s.key.equals('account'))).getSingleOrNull();
    return row == null
        ? null
        : (jsonDecode(row.value) as Map<String, Object?>)['id'] as String?;
  }
}
