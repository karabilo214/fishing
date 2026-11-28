import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/sync/sync_engine_factory.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
    if (await store.read() == null) {
      return true; // signed out: nothing to sync
    }

    final db = AppDatabase();
    try {
      final client = buildApiClient(
        environment: AppEnvironment.fromDefines(),
        store: store,
        // The session ended on the server: drop local data like a sign-out.
        onSessionExpired: db.clearAll,
      );
      final report = await buildSyncEngine(db, client).sync();

      // false asks WorkManager to retry later with its own backoff.
      return !report.offline;
    } finally {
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
