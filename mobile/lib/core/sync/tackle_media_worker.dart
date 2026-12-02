import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/data/tackle_sync_handler.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';

/// Bridges local databases using intents committed with the tackle edit.
/// Network requests stay outside the main database transaction.
class TackleMediaWorker {
  new({
    required this.db,
    required this.media,
    required this.context,
    this.canWork,
    this.onReady,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  final AppDatabase db;
  final MediaRepository media;
  final MediaOwnerContext Function() context;
  final Future<bool> Function()? canWork;
  final void Function()? onReady;
  final DateTime Function() _clock;
  CancelToken? _requestCancel;
  bool _stopped = false;

  void invalidate() {
    _stopped = true;
    _requestCancel?.cancel('tackle_session_changed');
  }

  Future<void>? _running;
  bool _again = false;

  Future<void> runOnce() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _drain().whenComplete(() => _running = null);
  }

  Future<void> _drain() async {
    do {
      _again = false;
      await _run();
    } while (_again);
  }

  Future<bool> _current(MediaOwnerContext captured) async {
    bool matches() {
      final now = context();
      return !_stopped &&
          now.ownerId == captured.ownerId &&
          now.sessionEpoch == captured.sessionEpoch &&
          now.cloudAllowed == captured.cloudAllowed;
    }

    if (!matches()) return false;
    final allowed = canWork == null || await canWork!();
    return allowed && matches();
  }

  Future<void> _run() async {
    final captured = context();
    final owner = captured.ownerId;
    if (owner == null || !await _current(captured)) return;
    final intents = await (db.select(
      db.tackleMediaIntents,
    )..where((row) => row.ownerId.equals(owner))).get();
    for (final intent in intents) {
      if (!await _current(captured)) return;
      try {
        final ids = (jsonDecode(intent.photoIds) as List).cast<String>();
        if (intent.action == 'upload' && captured.cloudAllowed) {
          var ready = true;
          for (final id in ids) {
            if (!await _current(captured)) return;
            final asset = await media.read(owner, id);
            if (asset == null || asset.remoteDeleted) {
              ready = false;
              continue;
            }
            if (asset.remote != null) continue;
            ready = false;
            final job = await media.uploadStatus(owner, id);
            if (job == null &&
                await _current(captured) &&
                await _exists(intent)) {
              await media.enqueueUpload(owner, id);
            }
          }
          if (ready && await _remove(intent, captured)) onReady?.call();
        } else if (intent.action == 'delete' &&
            intent.state == 'awaiting_media' &&
            captured.cloudAllowed) {
          await _retryCloudDelete(intent, captured, ids);
        } else if (intent.action == 'delete' && intent.state == 'ready') {
          // A main-DB writer lock also serializes new attachments and session
          // switches. Local unlink is awaited; no network work is started here.
          await db.transaction(() async {
            if (!await _current(captured) || !await _exists(intent)) return;
            final rows = await (db.select(
              db.tackleItems,
            )..where((row) => row.ownerId.equals(owner))).get();
            final used = <String>{};
            for (final row in rows) {
              final item = TackleItem.fromJson(
                jsonDecode(row.payload) as Map<String, Object?>,
              );
              if (item.ownerId != owner || item.id != row.id) {
                throw const FormatException('Invalid private tackle identity.');
              }
              used.addAll(item.photoIds);
            }
            for (final id in ids) {
              if (!await _current(captured)) return;
              if (!used.contains(id)) await media.deleteLocalPhoto(owner, id);
            }
            if (!await _current(captured)) return;
            await (db.delete(
              db.tackleMediaIntents,
            )..where((row) => row.id.equals(intent.id))).go();
          });
        }
      } on Object {
        // Keep the durable intent. The UI sees a fixed code, never a file path.
        await db.transaction(() async {
          if (!await _current(captured) || !await _exists(intent)) return;
          final payload = jsonDecode(intent.payload) as Map<String, Object?>;
          if (payload['error_code'] == 'tackle_media_pending' &&
              intent.state != 'awaiting_media') {
            return;
          }
          payload['error_code'] = 'tackle_media_pending';
          if (intent.state == 'awaiting_media') {
            payload['next_attempt_at'] = _clock()
                .toUtc()
                .add(const Duration(seconds: 30))
                .toIso8601String();
          }
          await (db.update(
            db.tackleMediaIntents,
          )..where((row) => row.id.equals(intent.id))).write(
            TackleMediaIntentsCompanion(payload: Value(jsonEncode(payload))),
          );
        });
      }
    }
  }

  Future<void> _retryCloudDelete(
    TackleMediaIntentRow intent,
    MediaOwnerContext captured,
    List<String> ids,
  ) async {
    final payload = jsonDecode(intent.payload) as Map<String, Object?>;
    final next = payload['next_attempt_at'] as String?;
    if (next != null && DateTime.parse(next).isAfter(_clock())) return;
    final version = payload['base_version'];
    if (version is! int || version < 1 || !await _current(captured)) return;
    final cancel = CancelToken();
    _requestCancel = cancel;
    try {
      if (_stopped || !await _current(captured) || cancel.isCancelled) return;
      final response = await media.api.dio.delete<Object?>(
        '/tackle/${intent.tackleId}',
        data: {
          'base_version': version,
          'delete_photos': true,
          'delete_photo_ids': ids,
        },
        cancelToken: cancel,
        options: Options(
          followRedirects: false,
          headers: {
            'X-Account-Scope': sha256
                .convert(utf8.encode(intent.ownerId))
                .toString(),
          },
        ),
      );
      if (!await _current(captured)) return;
      final envelope = response.data;
      final record = envelope is Map ? envelope['data'] : null;
      if (record is! Map ||
          record['deleted'] != true ||
          record['version'] is! int ||
          (record['version']! as int) < 1) {
        throw const FormatException('Invalid tackle deletion result.');
      }
      await db.transaction(() async {
        if (!await _current(captured) || !await _exists(intent)) return;
        await applyTacklePhotoDeletionOutcome(
          db,
          intent.ownerId,
          intent.tackleId,
          record['version']! as int,
          record.cast<String, Object?>(),
        );
        final current = await (db.select(
          db.tackleMediaIntents,
        )..where((row) => row.id.equals(intent.id))).getSingleOrNull();
        if (current != null && current.state == 'awaiting_media') {
          final data = jsonDecode(current.payload) as Map<String, Object?>;
          data['next_attempt_at'] = _clock()
              .toUtc()
              .add(const Duration(seconds: 30))
              .toIso8601String();
          await (db.update(
            db.tackleMediaIntents,
          )..where((row) => row.id.equals(current.id))).write(
            TackleMediaIntentsCompanion(payload: Value(jsonEncode(data))),
          );
        }
      });
      _again = true;
    } finally {
      if (identical(_requestCancel, cancel)) _requestCancel = null;
    }
  }

  Future<bool> _exists(TackleMediaIntentRow intent) async =>
      await (db.select(db.tackleMediaIntents)..where(
            (row) =>
                row.id.equals(intent.id) &
                row.ownerId.equals(intent.ownerId) &
                row.action.equals(intent.action) &
                row.tackleId.equals(intent.tackleId) &
                row.state.equals(intent.state) &
                row.photoIds.equals(intent.photoIds) &
                row.payload.equals(intent.payload),
          ))
          .getSingleOrNull() !=
      null;

  Future<bool> _remove(
    TackleMediaIntentRow intent,
    MediaOwnerContext captured,
  ) => db.transaction(() async {
    if (!await _current(captured) || !await _exists(intent)) return false;
    await (db.delete(
      db.tackleMediaIntents,
    )..where((row) => row.id.equals(intent.id))).go();
    return true;
  });
}
