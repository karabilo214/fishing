import 'dart:async';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/sync/sync_api.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/profile/data/profile_sync_handler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final syncQueueProvider = Provider<SyncQueue>(
  (ref) => SyncQueue(ref.watch(appDatabaseProvider)),
);

final syncEngineProvider = Provider<SyncEngine>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return SyncEngine(
    db: db,
    api: SyncApi(ref.watch(apiClientProvider)),
    queue: ref.watch(syncQueueProvider),
    handlers: [ProfileSyncHandler(db), PreferencesSyncHandler(db)],
  );
});

/// Starts synchronisation when it makes sense: after sign-in, when the app
/// returns to the foreground and shortly after local changes.
class SyncCoordinator {
  new(this._ref) {
    _ref.listen(sessionControllerProvider, (previous, next) {
      if (next is SignedIn && previous is! SignedIn) {
        unawaited(syncNow());
      }
    }, fireImmediately: true);
  }

  static const _debounce = Duration(seconds: 2);

  final Ref _ref;
  Timer? _timer;

  Future<void> syncNow() async {
    if (_ref.read(sessionControllerProvider) is! SignedIn) {
      return;
    }
    await _ref.read(syncEngineProvider).sync();
  }

  /// Coalesces bursts of local edits into one sync run.
  void requestSync() {
    _timer?.cancel();
    _timer = Timer(_debounce, () => unawaited(syncNow()));
  }

  void dispose() => _timer?.cancel();
}

final syncCoordinatorProvider = Provider<SyncCoordinator>((ref) {
  final coordinator = SyncCoordinator(ref);
  ref.onDispose(coordinator.dispose);
  return coordinator;
});
