import 'dart:async';
import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/media_coordinator.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/core/sync/tackle_media_worker.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TackleMediaCoordinator {
  new(this.ref) {
    if (!ref.read(mediaCoordinatorEnabledProvider)) return;
    ref.listen(
      mediaOwnerContextProvider,
      (_, next) => _owner(next),
      fireImmediately: true,
    );
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(resume()),
    );
  }
  final Ref ref;
  StreamSubscription<Object?>? _intents;
  StreamSubscription<Object?>? _jobs;
  Timer? _timer;
  TackleMediaWorker? _worker;
  bool _disposed = false;
  String? _jobFingerprint;

  void _owner(MediaOwnerContext access) {
    unawaited(_intents?.cancel());
    unawaited(_jobs?.cancel());
    _worker?.invalidate();
    _worker = null;
    _jobFingerprint = null;
    final owner = access.ownerId;
    if (owner == null) return;
    final db = ref.read(appDatabaseProvider);
    final media = ref.read(mediaRepositoryProvider);
    _worker = TackleMediaWorker(
      db: db,
      media: media,
      context: () => ref.mounted
          ? ref.read(mediaOwnerContextProvider)
          : const MediaOwnerContext.none(),
      onReady: () {
        if (!_disposed && ref.read(mediaOwnerContextProvider).cloudAllowed) {
          ref.read(syncCoordinatorProvider).requestSync();
        }
      },
    );
    _intents =
        (db.select(db.tackleMediaIntents)
              ..where((row) => row.ownerId.equals(owner)))
            .watch()
            .listen((_) => unawaited(resume()));
    _jobs = media.watchUploads(owner).listen((jobs) {
      final entries = jobs.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      final value = jsonEncode([
        for (final row in entries) [row.key, row.value['state']],
      ]);
      if (_disposed || value == _jobFingerprint) return;
      _jobFingerprint = value;
      unawaited(resume());
    });
    unawaited(resume());
  }

  Future<void> resume() async {
    if (_disposed) return;
    try {
      await _worker?.runOnce();
    } on Object {
      /* Intents remain durable. */
    }
  }

  void dispose() {
    _disposed = true;
    _worker?.invalidate();
    _timer?.cancel();
    unawaited(_intents?.cancel());
    unawaited(_jobs?.cancel());
  }
}

final tackleMediaCoordinatorProvider = Provider<TackleMediaCoordinator>((ref) {
  final value = TackleMediaCoordinator(ref);
  ref.onDispose(value.dispose);
  return value;
});
