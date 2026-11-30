import 'dart:async';
import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/sync/sync_api.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';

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
  }) : _handlers = {for (final h in handlers) h.entity: h};

  static const cursorKey = 'pull_cursor';

  final AppDatabase _db;
  final SyncApi _api;
  final SyncQueue _queue;
  final Map<String, SyncEntityHandler> _handlers;

  /// Whether the local copy has the records every account has. When it
  /// does not, a moved cursor would never bring them back: pull from zero.
  final Future<bool> Function()? _hasBaseline;
  Future<SyncReport>? _running;

  Future<SyncReport> sync() =>
      _running ??= _run().whenComplete(() => _running = null);

  Future<SyncReport> _run() async {
    await _queue.recoverInterrupted();

    var pushed = 0;
    var conflicts = 0;
    var failed = 0;

    try {
      while (true) {
        final batch = await _queue.due();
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
    } on NetworkFailure {
      return SyncReport(
        pushed: pushed,
        conflicts: conflicts,
        failed: failed,
        offline: true,
      );
    }
  }

  Future<(int, int, int)> _push(List<OutboxData> batch) async {
    await _queue.markProcessing(batch);

    final List<PushResult> results;
    try {
      results = await _api.push(batch);
    } on AppFailure catch (e) {
      await _queue.scheduleRetry(batch, e.toString());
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
        await _queue.scheduleRetry([op], 'missing result');
        continue;
      }

      switch (result.status) {
        case PushStatus.applied:
          await _db.transaction(() async {
            await handler.onApplied(op, result.version!, result.record!);
            await _queue.remove(op);
          });
          applied++;
        case PushStatus.conflict:
          await _db.transaction(() async {
            final rebased = await handler.onConflict(
              op,
              result.version!,
              result.record!,
            );
            await _queue.remove(op);
            if (rebased != null && rebased.isNotEmpty) {
              await _queue.enqueueUpsert(
                entity: op.entity,
                recordId: op.recordId,
                baseVersion: result.version,
                data: rebased,
              );
            }
          });
          conflicts++;
        case PushStatus.rejected:
          await _queue.markFailed(op, result.code ?? 'rejected');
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
      final page = await _api.pull(cursor);

      await _db.transaction(() async {
        for (final change in page.changes) {
          final handler = _handlers[change.entity];
          if (handler == null ||
              await _queue.hasUnsent(change.entity, change.id)) {
            continue;
          }
          await handler.applyRemote(change);
        }
        // The cursor moves only together with the applied changes.
        await _writeCursor(page.cursor);
      });

      pulled += page.changes.length;
      cursor = page.cursor;

      if (!page.hasMore) {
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
