import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/favorites/domain/favorite_waterbody.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

/// Protocol name of the synchronised entity.
const favoriteEntity = 'favorite_waterbody';

/// Favourites of the current owner (an account or the guest). The interface
/// reads only the local copy; an account's changes are queued for sync.
class FavoritesRepository {
  const new(
    this._db,
    this._queue,
    this._onChanged, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final SyncQueue _queue;
  final void Function() _onChanged;
  final DateTime Function() _clock;

  /// Newest first.
  Stream<List<FavoriteWaterbody>> watch(String ownerId) =>
      (_db.select(_db.favoriteWaterbodies)
            ..where((f) => f.userId.equals(ownerId))
            ..orderBy([(f) => OrderingTerm.desc(f.addedAt)]))
          .watch()
          .map((rows) => [for (final r in rows) toFavorite(r)]);

  Stream<bool> watchIsFavorite(String ownerId, String waterbodyId) =>
      (_db.selectOnly(_db.favoriteWaterbodies)
            ..addColumns([_db.favoriteWaterbodies.waterbodyId.count()])
            ..where(
              _db.favoriteWaterbodies.userId.equals(ownerId) &
                  _db.favoriteWaterbodies.waterbodyId.equals(waterbodyId),
            ))
          .map(
            (r) =>
                (r.read(_db.favoriteWaterbodies.waterbodyId.count()) ?? 0) > 0,
          )
          .watchSingle();

  Future<void> setFavorite(
    String ownerId, {
    required String waterbodyId,
    required bool favorite,
    String? name,
    double? latitude,
    double? longitude,
  }) async {
    await _db.transaction(() async {
      final t = _db.favoriteWaterbodies;
      if (favorite) {
        await _db
            .into(t)
            .insertOnConflictUpdate(
              FavoriteWaterbodiesCompanion.insert(
                userId: ownerId,
                waterbodyId: waterbodyId,
                name: Value(name),
                latitude: Value(latitude),
                longitude: Value(longitude),
                addedAt: _clock(),
              ),
            );
      } else {
        await (_db.delete(t)..where(
              (f) =>
                  f.userId.equals(ownerId) & f.waterbodyId.equals(waterbodyId),
            ))
            .go();
      }
      // A guest's favourites stay on the phone (moved on sign-in with consent).
      if (ownerId != guestUserId) {
        // A set has nothing to merge: the last state wins on the server.
        await _queue.enqueueUpsert(
          entity: favoriteEntity,
          recordId: waterbodyId,
          baseVersion: null,
          data: {'favorite': favorite},
        );
      }
    });
    if (ownerId != guestUserId) {
      _onChanged();
    }
  }

  static FavoriteWaterbody toFavorite(FavoriteWaterbodyRow r) =>
      FavoriteWaterbody(
        waterbodyId: r.waterbodyId,
        name: r.name,
        latitude: r.latitude,
        longitude: r.longitude,
        addedAt: r.addedAt,
      );
}

final favoritesRepositoryProvider = Provider<FavoritesRepository>(
  (ref) => FavoritesRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(syncQueueProvider),
    () => ref.read(syncCoordinatorProvider).requestSync(),
  ),
);

/// Whose favourites are shown: the account, the guest, or nobody.
final favoritesOwnerProvider = Provider<String?>(
  (ref) => switch (ref.watch(sessionControllerProvider)) {
    SignedIn(:final account) => account.id,
    Guest() => guestUserId,
    _ => null,
  },
);

final StreamProviderFamily<List<FavoriteWaterbody>, String> favoritesProvider =
    StreamProvider.autoDispose.family<List<FavoriteWaterbody>, String>(
      (ref, ownerId) => ref.watch(favoritesRepositoryProvider).watch(ownerId),
    );

final StreamProviderFamily<bool, (String, String)> isFavoriteProvider =
    StreamProvider.autoDispose.family<bool, (String, String)>(
      (ref, key) => ref
          .watch(favoritesRepositoryProvider)
          .watchIsFavorite(key.$1, key.$2),
    );
