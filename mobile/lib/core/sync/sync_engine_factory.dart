import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/sync/sync_api.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/profile/data/profile_sync_handler.dart';

/// The single place listing synchronised entities; used by the app and by the
/// background task. New entities add their handler here.
SyncEngine buildSyncEngine(AppDatabase db, ApiClient client) => SyncEngine(
  db: db,
  api: SyncApi(client),
  queue: SyncQueue(db),
  handlers: [ProfileSyncHandler(db), PreferencesSyncHandler(db)],
);
