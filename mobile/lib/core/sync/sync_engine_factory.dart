import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/sync/media_metadata_sync_handler.dart';
import 'package:fishtactix/core/sync/sync_api.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/favorites/data/favorite_sync_handler.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/profile/data/profile_sync_handler.dart';
import 'package:fishtactix/features/tackle/data/tackle_sync_handler.dart';
import 'package:fishtactix/features/trips/data/trip_sync_handler.dart';

/// The single place listing synchronised entities; used by the app and by the
/// background task. New entities add their handler here.
SyncEngine buildSyncEngine(
  AppDatabase db,
  ApiClient client, {
  MediaRepository? media,
  MediaRepository Function()? mediaFactory,
  bool Function()? sessionIsCurrent,
}) => SyncEngine(
  db: db,
  guardSession: true,
  sessionIsCurrent: sessionIsCurrent,
  api: SyncApi(client),
  queue: SyncQueue(db),
  handlers: [
    ProfileSyncHandler(db),
    PreferencesSyncHandler(db),
    FavoriteSyncHandler(db),
    TripSyncHandler(db),
    MediaMetadataSyncHandler(db, media, resolveMedia: mediaFactory),
    TackleSyncHandler(
      db,
      photosReady: (owner, ids) async {
        final repository = media ?? mediaFactory?.call();
        if (repository == null) return false;
        final captured = repository.context();
        if (captured.ownerId != owner || !captured.cloudAllowed) return false;
        for (final id in ids) {
          final asset = await repository.read(owner, id);
          if (asset == null || asset.remote == null || asset.remoteDeleted) {
            return false;
          }
        }
        final now = repository.context();
        return now.ownerId == owner &&
            now.cloudAllowed &&
            now.sessionEpoch == captured.sessionEpoch;
      },
    ),
  ],
  hasBaseline: () => hasAccountBaseline(db),
);

/// Every account has a profile and display units on the server; a signed-in
/// copy without them is incomplete (found on a phone: the profile screen
/// waited forever while the cursor had already moved past them).
Future<bool> hasAccountBaseline(AppDatabase db) async {
  final account = await (db.select(
    db.syncState,
  )..where((s) => s.key.equals('account'))).getSingleOrNull();
  if (account == null) {
    return true;
  }
  final userId =
      (jsonDecode(account.value) as Map<String, Object?>)['id']! as String;
  final profile = await (db.select(
    db.profiles,
  )..where((p) => p.userId.equals(userId))).getSingleOrNull();
  final units = await (db.select(
    db.preferences,
  )..where((p) => p.userId.equals(userId))).getSingleOrNull();
  return profile != null && units != null;
}
