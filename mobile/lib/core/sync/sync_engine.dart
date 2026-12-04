import 'dart:async';
import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/sync/sync_api.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:uuid/uuid.dart';

/// Outcome of one synchronisation run.
class SyncReport {
  const new({
    this.pushed = 0,
    this.conflicts = 0,
    this.failed = 0,
    this.pulled = 0,
    this.offline = false,
  });

  final int pushed;
  final int conflicts;
  final int failed;
  final int pulled;

  /// The run stopped because there was no connection; it will be retried.
  final bool offline;
}

/// Pushes the outbox, then pulls server changes (docs/OFFLINE_SYNC.md).
/// Only one run at a time: concurrent calls join the running one.
class SyncEngine {
  new({
    required this._db,
    required this._api,
    required this._queue,
    required List<SyncEntityHandler> handlers,
    this._hasBaseline,
    this.guardSession = false,
    this.sessionIsCurrent,
  }) : _handlers = {for (final h in handlers) h.entity: h};

  final bool guardSession;
  final bool Function()? sessionIsCurrent;
  String? _sessionToken;
  String? _accountId;
  String? _generation;
  static const _runKey = 'sync_active_run';

  Future<bool> _beginSession() => _db.transaction(() async {
    if (!guardSession) return true;
    if (sessionIsCurrent?.call() == false) return false;
    final ending = await (_db.select(
      _db.syncState,
    )..where((r) => r.key.equals('session_ending'))).getSingleOrNull();
    if (ending != null) return false;
    final row = await (_db.select(
      _db.syncState,
    )..where((r) => r.key.equals('account'))).getSingleOrNull();
    if (row == null) return false;
    final account = jsonDecode(row.value) as Map<String, Object?>;
    _accountId = account['id'] as String?;
    _generation =
        (await (_db.select(_db.syncState)
                  ..where((r) => r.key.equals('session_generation')))
                .getSingleOrNull())
            ?.value;
    if (_accountId == null) return false;
    _sessionToken = const Uuid().v4();
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(key: _runKey, value: _sessionToken!),
        );
    return true;
  });

  Future<void> _ensureSession() async {
    if (!guardSession) return;
    if (sessionIsCurrent?.call() == false) throw const _SyncSessionChanged();
    final rows =
        await (_db.select(_db.syncState)..where(
              (r) => r.key.isIn([
                'account',
                _runKey,
                'session_ending',
                'session_generation',
              ]),
            ))
            .get();
    final values = {for (final row in rows) row.key: row.value};
    String? currentAccount;
    try {
      final account = jsonDecode(values['account'] ?? 'null');
      if (account is Map<String, Object?>) {
        currentAccount = account['id'] as String?;
      }
    } on Object {
      // A malformed session is never accepted as an active account.
    }
    if (values.containsKey('session_ending') ||
        currentAccount != _accountId ||
        values[_runKey] != _sessionToken ||
        values['session_generation'] != _generation) {
      throw const _SyncSessionChanged();
    }
  }

  static const cursorKey = 'pull_cursor';

  final AppDatabase _db;
  final SyncApi _api;
  final SyncQueue _queue;
  final Map<String, SyncEntityHandler> _handlers;

  /// Whether the local copy has the records every account has. When it
  /// does not, a moved cursor would never bring them back: pull from zero.
  final Future<bool> Function()? _hasBaseline;
  Future<SyncReport>? _running;

  Future<SyncReport> sync() {
    final running = _running;
    if (running == null) {
      return _running = _run().whenComplete(() => _running = null);
    }
    if (!guardSession) return running;
    // A new account joining an old run must get its own run after cancellation.
    return running.then((report) async {
      try {
        await _ensureSession();
        return report;
      } on _SyncSessionChanged {
        return await sync();
      }
    });
  }

  Future<SyncReport> _run() async {
    if (!await _beginSession()) return const SyncReport();
    var pushed = 0;
    var conflicts = 0;
    var failed = 0;

    try {
      await _db.transaction(() async {
        await _ensureSession();
        await _queue.recoverInterrupted();
      });

      while (true) {
        await _ensureSession();
        final batch = await _readyBatch();
        if (batch.isEmpty) {
          break;
        }

        final outcome = await _push(batch);
        pushed += outcome.$1;
        conflicts += outcome.$2;
        failed += outcome.$3;
      }

      final pulled = await _pull();

      return SyncReport(
        pushed: pushed,
        conflicts: conflicts,
        failed: failed,
        pulled: pulled,
      );
    } on _SyncSessionChanged {
      return SyncReport(pushed: pushed, conflicts: conflicts, failed: failed);
    } on NetworkFailure {
      return SyncReport(
        pushed: pushed,
        conflicts: conflicts,
        failed: failed,
        offline: true,
      );
    }
  }

  Future<List<OutboxData>> _readyBatch() async {
    for (final handler in _handlers.values) {
      if (handler case final SyncPreparation preparation) {
        await _db.transaction(() async {
          await _ensureSession();
          await preparation.preparePush();
          await _ensureSession();
        });
      }
    }
    final ready = <OutboxData>[];
    int? after;
    while (ready.length < SyncApi.maxPush) {
      await _ensureSession();
      final limit = SyncApi.maxPush - ready.length;
      final page = await _queue.due(limit: limit, afterId: after);
      if (page.isEmpty) break;
      for (final operation in page) {
        after = operation.id;
        final handler = _handlers[operation.entity];
        if (handler case final SyncPushPrerequisite prerequisite) {
          if (!await prerequisite.canPush(operation)) continue;
        }
        await _ensureSession();
        ready.add(operation);
      }
      if (page.length < limit) break;
    }
    return ready;
  }

  Future<(int, int, int)> _push(List<OutboxData> batch) async {
    await _ensureSession();
    await _db.transaction(() async {
      await _ensureSession();
      await _queue.markProcessing(batch);
      await _ensureSession();
    });

    final List<PushResult> results;
    try {
      await _ensureSession();
      results = await _api.push(batch, accountId: _accountId);
      await _ensureSession();
    } on AppFailure catch (e) {
      await _ensureSession();
      await _db.transaction(() async {
        await _ensureSession();
        await _queue.scheduleRetry(batch, e.toString());
        await _ensureSession();
      });
      rethrow;
    }

    final byOpId = {for (final r in results) r.opId: r};
    var applied = 0;
    var conflicts = 0;
    var failed = 0;

    for (final op in batch) {
      final result = byOpId[op.opId];
      final handler = _handlers[op.entity];

      if (result == null || handler == null) {
        await _db.transaction(() async {
          await _ensureSession();
          await _queue.scheduleRetry([op], 'missing result');
          await _ensureSession();
        });
        continue;
      }

      switch (result.status) {
        case PushStatus.applied:
          await _db.transaction(() async {
            await _ensureSession();
            await handler.onApplied(op, result.version!, result.record!);
            await _ensureSession();
            await _queue.remove(op);
            await _ensureSession();
          });
          applied++;
        case PushStatus.conflict:
          await _db.transaction(() async {
            await _ensureSession();
            final rebased = await handler.onConflict(
              op,
              result.version!,
              result.record!,
            );
            await _ensureSession();
            await _queue.remove(op);
            await _ensureSession();
            if (rebased != null && rebased.isNotEmpty) {
              await _queue.enqueueUpsert(
                entity: op.entity,
                recordId: op.recordId,
                baseVersion: result.version,
                data: rebased,
              );
            }
            await _ensureSession();
          });
          conflicts++;
        case PushStatus.rejected:
          await _ensureSession();
          await _db.transaction(() async {
            await _ensureSession();
            final code = result.code ?? 'rejected';
            await _queue.markFailed(op, code);
            if (handler is SyncRejectionObserver) {
              await (handler as SyncRejectionObserver).onRejected(op, code);
            }
            await _ensureSession();
          });
          failed++;
      }
    }

    return (applied, conflicts, failed);
  }

  Future<int> _pull() async {
    var pulled = 0;
    var cursor = await _readCursor();
    final hasBaseline = _hasBaseline;
    if (cursor != '0' && hasBaseline != null && !await hasBaseline()) {
      cursor = '0';
    }

    while (true) {
      await _ensureSession();
      final page = await _api.pull(cursor, accountId: _accountId);

      await _db.transaction(() async {
        await _ensureSession();
        for (final change in page.changes) {
          final handler = _handlers[change.entity];
          if (handler == null ||
              (await _queue.hasUnsent(change.entity, change.id) &&
                  !(handler is SyncUnsentPullObserver &&
                      await (handler as SyncUnsentPullObserver)
                          .observesUnsentPull(change)))) {
            continue;
          }
          await handler.applyRemote(change);
          await _ensureSession();
        }
        // The cursor moves only together with the applied changes.
        await _writeCursor(page.cursor);
      });

      pulled += page.changes.length;
      cursor = page.cursor;

      if (!page.hasMore) {
        await _db.transaction(() async {
          await _ensureSession();
          for (final handler in _handlers.values) {
            if (handler case final SyncPullObserver observer) {
              await observer.pullCompleted();
            }
          }
          await _ensureSession();
        });
        return pulled;
      }
    }
  }

  Future<String> _readCursor() async {
    final row = await (_db.select(
      _db.syncState,
    )..where((s) => s.key.equals(cursorKey))).getSingleOrNull();
    return row?.value ?? '0';
  }

  Future<void> _writeCursor(String cursor) => _db
      .into(_db.syncState)
      .insertOnConflictUpdate(
        SyncStateCompanion.insert(key: cursorKey, value: cursor),
      );
}

/// Decodes the JSON payload of an outbox entry.
Map<String, Object?> outboxData(OutboxData op) =>
    jsonDecode(op.data) as Map<String, Object?>;

final class _SyncSessionChanged implements Exception {
  const new();
}
