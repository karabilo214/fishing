import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/features/media/data/media_repository.dart';

/// Metadata is durable in the retained vault before the main pull cursor moves.
class MediaMetadataSyncHandler implements SyncEntityHandler {
  const new(this.db, this.media, {this.resolveMedia});
  final AppDatabase db;
  final MediaRepository? media;
  final MediaRepository Function()? resolveMedia;
  @override
  String get entity => 'media';

  Future<void> _store(
    String id,
    int version,
    Map<String, Object?>? data,
  ) async {
    final repository = media ?? resolveMedia?.call();
    final row = await (db.select(
      db.syncState,
    )..where((r) => r.key.equals('account'))).getSingleOrNull();
    final owner = row == null
        ? null
        : (jsonDecode(row.value) as Map<String, Object?>)['id'] as String?;
    if (repository == null || owner == null) {
      throw const NetworkFailure(timeout: false);
    }
    final before = repository.context();
    bool current() {
      final now = repository.context();
      return now.cloudAllowed &&
          now.ownerId == owner &&
          now.sessionEpoch == before.sessionEpoch;
    }

    if (!current()) throw const NetworkFailure(timeout: false);
    await repository.applyRemoteMetadata(owner, id, version.toString(), data);
    if (!current()) throw const NetworkFailure(timeout: false);
  }

  @override
  Future<void> applyRemote(SyncChange change) =>
      _store(change.id, change.version, change.deleted ? null : change.data);
  @override
  Future<void> onApplied(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) => _store(op.recordId, version, record['deleted'] == true ? null : record);
  @override
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) async {
    await _store(
      op.recordId,
      version,
      record['deleted'] == true ? null : record,
    );
    return record['deleted'] == true ? null : {'deleted': true};
  }
}
