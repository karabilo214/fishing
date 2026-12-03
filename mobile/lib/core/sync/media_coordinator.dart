import 'dart:async';
import 'dart:convert';

import 'package:fishtactix/core/sync/background_sync.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Wakes only already-authorised uploads; selecting a photo never queues one.
class MediaCoordinator {
  new(this.ref) {
    if (!ref.read(mediaCoordinatorEnabledProvider)) return;
    ref.listen(
      mediaOwnerContextProvider,
      (_, next) => _owner(next),
      fireImmediately: true,
    );
    unawaited(_recoverPicker());
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(resume()),
    );
  }
  final Ref ref;
  Timer? _timer;
  StreamSubscription<Map<String, Map<String, Object?>>>? _jobs;
  String? _fingerprint;
  bool _disposed = false;
  Future<void> _recoverPicker() async {
    try {
      await ref.read(mediaRepositoryProvider).recoverPicker();
    } on Object {
      /* The persistent picker intent remains available for retry. */
    }
  }

  void _owner(MediaOwnerContext next) {
    unawaited(_jobs?.cancel());
    _jobs = null;
    _fingerprint = null;
    final owner = next.ownerId;
    if (owner == null) return;
    unawaited(_recover(owner));
    if (!next.cloudAllowed) return;
    _jobs = ref.read(mediaRepositoryProvider).watchUploads(owner).listen((
      jobs,
    ) {
      if (_disposed) return;
      final intents =
          jobs.entries
              .where(
                (e) =>
                    (['pending', 'retry'].contains(e.value['state']) ||
                    e.value['delete_requested'] == true),
              )
              .toList()
            ..sort((a, b) => a.key.compareTo(b.key));
      final value = jsonEncode([
        for (final e in intents)
          [
            e.key,
            e.value['state'],
            e.value['attempts'],
            e.value['next_attempt_at'],
            e.value['delete_requested'],
          ],
      ]);
      if (value == _fingerprint) return;
      _fingerprint = value;
      if (intents.isEmpty) {
        // Only existing, explicitly authorised jobs can make references ready.
        if (jobs.values.any((job) => job['state'] == 'synced')) {
          ref.read(syncCoordinatorProvider).requestSync();
        }
        return;
      }
      unawaited(ref.read(backgroundSyncProvider).requestOnce());
      unawaited(resume());
    });
  }

  Future<void> _recover(String owner) async {
    try {
      await ref.read(mediaRepositoryProvider).recoverLocalProcessing(owner);
      await resume();
    } on Object {
      /* Recoverable state is retained in the private vault. */
    }
  }

  Future<void> resume() async {
    if (_disposed || !ref.read(mediaOwnerContextProvider).cloudAllowed) return;
    try {
      await ref.read(mediaRepositoryProvider).uploadPending();
    } on Object {
      /* The durable job records its retry state. */
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_jobs?.cancel());
  }
}

final mediaCoordinatorProvider = Provider<MediaCoordinator>((ref) {
  final coordinator = MediaCoordinator(ref);
  ref.onDispose(coordinator.dispose);
  return coordinator;
});

/// The application composition installs native media services.
final mediaCoordinatorEnabledProvider = Provider<bool>((ref) => false);
