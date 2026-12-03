import 'dart:async';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_epoch.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/sync/background_sync.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_engine_factory.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final syncQueueProvider = Provider<SyncQueue>(
  (ref) => SyncQueue(ref.watch(appDatabaseProvider)),
);

final syncEngineProvider = Provider<SyncEngine>((ref) {
  final epoch = ref.watch(sessionEpochProvider);
  return buildSyncEngine(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
    mediaFactory: () => ref.read(mediaRepositoryProvider),
    sessionIsCurrent: () =>
        ref.mounted &&
        !epoch.ending &&
        ref.read(sessionEpochProvider).value == epoch.value,
  );
});

/// Starts synchronisation when it makes sense: after sign-in, when the app
/// returns to the foreground and shortly after local changes. Background
/// work (WorkManager) covers the time when the app is closed.
class SyncCoordinator {
  new(this._ref) {
    _ref.listen(sessionControllerProvider, (previous, next) {
      if (next is SignedIn && previous is! SignedIn) {
        unawaited(syncNow());
        unawaited(_background.schedulePeriodic());
      } else if (next is SignedOut) {
        unawaited(_background.cancel());
      }
    }, fireImmediately: true);
    _changes = _ref
        .read(appDatabaseProvider)
        .customSelect(
          'SELECT 1 AS fishing_sync_changed',
          readsFrom: {_ref.read(appDatabaseProvider).fishingSyncRecords},
        )
        .watch()
        .listen((_) {
          if (_ref.read(sessionControllerProvider) is SignedIn) requestSync();
        });
  }

  static const _debounce = Duration(seconds: 2);

  final Ref _ref;
  Timer? _timer;
  StreamSubscription<Object?>? _changes;

  Future<void> syncNow() async {
    if (_ref.read(sessionControllerProvider) is! SignedIn) {
      return;
    }
    await _ref.read(syncEngineProvider).sync();
  }

  BackgroundSync get _background => _ref.read(backgroundSyncProvider);

  /// Coalesces bursts of local edits into one sync run. The background task
  /// is queued too, so the change is sent even if the app is closed or
  /// offline right now.
  void requestSync() {
    _timer?.cancel();
    _timer = Timer(_debounce, () => unawaited(syncNow()));
    unawaited(_background.requestOnce());
  }

  void dispose() {
    _timer?.cancel();
    unawaited(_changes?.cancel());
  }
}

final syncCoordinatorProvider = Provider<SyncCoordinator>((ref) {
  final coordinator = SyncCoordinator(ref);
  ref.onDispose(coordinator.dispose);
  return coordinator;
});
