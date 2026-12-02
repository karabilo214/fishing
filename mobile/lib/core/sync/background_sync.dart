import 'dart:convert';

import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/sync/background_session.dart';
import 'package:fishtactix/core/sync/sync_engine_factory.dart';
import 'package:fishtactix/core/sync/tackle_media_worker.dart';
import 'package:fishtactix/features/media/data/media_files.dart';
import 'package:fishtactix/features/media/data/media_processor.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:workmanager/workmanager.dart';

const _taskName = 'fishtactix.sync';
const _periodicName = 'sync-periodic';
const _onceName = 'sync-once';

/// Entry point of the background task (a separate isolate when the app is
/// closed).
@pragma('vm:entry-point')
void backgroundSyncDispatcher() {
  Workmanager().executeTask((task, input) async {
    const store = SecureTokenStore();
    final initialTokens = await store.read();
    if (initialTokens == null) {
      return true; // signed out: nothing to sync
    }

    final db = AppDatabase();
    final vault = MediaVault();
    MediaRepository? media;
    var context = const MediaOwnerContext.none();
    try {
      final rows =
          await (db.select(db.syncState)..where(
                (r) => r.key.isIn([
                  'account',
                  'session_ending',
                  'session_generation',
                ]),
              ))
              .get();
      final values = {for (final row in rows) row.key: row.value};
      if (values['account'] == null || values.containsKey('session_ending')) {
        return true;
      }
      final account = jsonDecode(values['account']!) as Map<String, Object?>;
      final owner = account['id']! as String;
      final generation = values['session_generation'];
      if (generation == null) return true;
      final session = BackgroundSession(db, owner, generation);
      final scopedStore = BackgroundTokenStore(store, session);
      if (account['email_verified'] != true ||
          account['deletion_scheduled_for'] != null) {
        return true;
      }
      context = MediaOwnerContext(
        ownerId: owner,
        cloudAllowed: true,
        sessionEpoch: 0,
      );
      final client = buildApiClient(
        environment: AppEnvironment.fromDefines(),
        store: scopedStore,
        onSessionExpired: () async {
          context = MediaOwnerContext(
            ownerId: null,
            cloudAllowed: false,
            sessionEpoch: context.sessionEpoch + 1,
          );
          media?.invalidateSession();
          await session.endKeepingPhotos(() async {
            await media?.retainOwner(owner);
          });
        },
      );
      media = MediaRepository(
        vault: vault,
        api: client,
        context: () => context,
        files: MediaFiles(),
        processor: const AndroidMediaProcessor(),
        picker: ImagePicker(),
        canUpload: () async =>
            await session.isCurrent() && await scopedStore.read() != null,
      );
      final tackleMedia = TackleMediaWorker(
        db: db,
        media: media,
        context: () => context,
        canWork: session.isCurrent,
      );
      await tackleMedia.runOnce();
      await media.uploadPending();
      await tackleMedia.runOnce();
      final report = await buildSyncEngine(db, client, media: media).sync();
      await tackleMedia.runOnce();
      final jobs = await (vault.select(
        vault.vaultJobs,
      )..where((r) => r.ownerId.equals(owner))).get();
      final retry = jobs.any((row) {
        final job = jsonDecode(row.payload) as Map<String, Object?>;
        return ['pending', 'processing', 'retry'].contains(job['state']) ||
            job['delete_requested'] == true;
      });
      final remainingMedia = await (db.select(
        db.tackleMediaIntents,
      )..where((row) => row.ownerId.equals(owner))).get();
      final cleanupRetry = remainingMedia.any(
        (row) =>
            row.action == 'delete' &&
            (row.state == 'ready' || row.state == 'awaiting_media'),
      );
      return !report.offline && !retry && !cleanupRetry;
    } finally {
      media?.dispose();
      await vault.close();
      await db.close();
    }
  });
}

/// Schedules synchronisation with Android WorkManager so queued changes reach
/// the server even when the app is closed (AC-016).
abstract interface class BackgroundSync {
  Future<void> initialize();

  /// Hourly sync while signed in, only with a network connection.
  Future<void> schedulePeriodic();

  /// Sync as soon as a network is available (after local changes).
  Future<void> requestOnce();

  Future<void> cancel();
}

class WorkManagerBackgroundSync implements BackgroundSync {
  const new();

  static final _network = Constraints(networkType: NetworkType.connected);

  @override
  Future<void> initialize() =>
      Workmanager().initialize(backgroundSyncDispatcher);

  @override
  Future<void> schedulePeriodic() => Workmanager().registerPeriodicTask(
    _periodicName,
    _taskName,
    frequency: const Duration(hours: 1),
    constraints: _network,
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );

  @override
  Future<void> requestOnce() => Workmanager().registerOneOffTask(
    _onceName,
    _taskName,
    constraints: _network,
    existingWorkPolicy: ExistingWorkPolicy.replace,
  );

  @override
  Future<void> cancel() async {
    await Workmanager().cancelByUniqueName(_periodicName);
    await Workmanager().cancelByUniqueName(_onceName);
  }
}

final backgroundSyncProvider = Provider<BackgroundSync>(
  (ref) => const WorkManagerBackgroundSync(),
);
