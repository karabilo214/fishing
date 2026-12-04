import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/sync_models.dart';

/// Local side of one synchronised entity type. Implemented by features.
abstract interface class SyncEntityHandler {
  /// Entity name in the protocol, e.g. "profile".
  String get entity;

  /// Applies a server change to the local copy. Not called while the record
  /// has unsent local changes (those are reconciled through push).
  Future<void> applyRemote(SyncChange change);

  /// The server accepted a pushed change: store its version and state.
  Future<void> onApplied(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  );

  /// The server has a newer version. Store it locally and return the data to
  /// re-send on top of it, or null if nothing needs re-sending. Must never
  /// drop the user's change silently (AC-024).
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  );
}

/// A local dependency gate evaluated before an operation enters a batch.
abstract interface class SyncPushPrerequisite {
  Future<bool> canPush(OutboxData operation);
}

/// Materialises retained owner intents before selecting the transient outbox.
abstract interface class SyncPreparation {
  Future<void> preparePush();
}

abstract interface class SyncPullObserver {
  Future<void> pullCompleted();
}

/// Selected handlers retain/reconcile remote parents while local intent exists.
abstract interface class SyncUnsentPullObserver {
  Future<bool> observesUnsentPull(SyncChange change);
}

/// Retains fixed API rejection codes outside the transient outbox.
abstract interface class SyncRejectionObserver {
  Future<void> onRejected(OutboxData operation, String code);
}
