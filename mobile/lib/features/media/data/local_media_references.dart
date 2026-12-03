import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/media/domain/media_deletion_guard.dart';
import 'package:fishtactix/features/media/domain/media_models.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

final localMediaReferencesProvider = Provider<LocalMediaReferences>(
  (ref) => LocalMediaReferences(
    ref.watch(appDatabaseProvider),
    ref.watch(mediaVaultProvider),
  ),
);

/// Called inside the main database transaction when attaching new images.
/// Existing missing images do not prevent unrelated edits to historical data.
class LocalMediaReferences implements MediaDeletionGuard {
  const new(this.db, this.vault);
  final AppDatabase db;
  final MediaVault vault;

  Future<Set<String>> usedIds(String owner) => usedPhotoIds(db, owner);

  static Future<Set<String>> usedPhotoIds(AppDatabase db, String owner) async {
    final used = <String>{};
    final tackle = await (db.select(
      db.tackleItems,
    )..where((row) => row.ownerId.equals(owner))).get();
    for (final row in tackle) {
      final item = TackleItem.fromJson(
        jsonDecode(row.payload) as Map<String, Object?>,
      );
      if (item.ownerId != owner || item.id != row.id) {
        throw const FormatException('Invalid private attachment identity.');
      }
      used.addAll(item.photoIds);
    }
    final catches = await db
        .customSelect(
          'SELECT media_id FROM catch_photo_links WHERE owner_id = ?',
          variables: [Variable.withString(owner)],
        )
        .get();
    used.addAll(catches.map((row) => row.read<String>('media_id')));
    final places = await (db.select(
      db.fishingPlacePhotos,
    )..where((r) => r.ownerId.equals(owner) & r.deleted.equals(false))).get();
    used.addAll(places.map((row) => row.mediaId));
    return used;
  }

  Future<Set<String>> pendingIds(String owner) async {
    final gates = await db
        .customSelect(
          'SELECT media_id FROM media_deletion_guards WHERE owner_id = ?',
          variables: [Variable.withString(owner)],
        )
        .get();
    final pending = gates.map((row) => row.read<String>('media_id')).toSet();
    final intents =
        await (db.select(db.tackleMediaIntents)..where(
              (row) => row.ownerId.equals(owner) & row.action.equals('delete'),
            ))
            .get();
    for (final row in intents) {
      pending.addAll((jsonDecode(row.photoIds) as List).cast<String>());
    }
    final jobs = await (vault.select(
      vault.vaultJobs,
    )..where((row) => row.ownerId.equals(owner))).get();
    for (final row in jobs) {
      final job = jsonDecode(row.payload) as Map<String, Object?>;
      if (job['delete_requested'] == true) pending.add(row.assetId);
    }
    return pending;
  }

  Future<List<MediaAsset>> validateNewAttachments(
    String owner,
    List<String> ids, {
    MediaPurpose? purpose,
  }) async {
    final pending = await pendingIds(owner);
    final assets = <MediaAsset>[];
    for (final id in ids) {
      if (pending.contains(id)) {
        throw const FormatException('A selected photo is pending deletion.');
      }
      final row =
          await (vault.select(vault.vaultAssets)
                ..where((row) => row.ownerId.equals(owner) & row.id.equals(id)))
              .getSingleOrNull();
      final asset = row == null
          ? null
          : MediaAsset.fromJson(
              jsonDecode(row.payload) as Map<String, Object?>,
            );
      if (asset == null ||
          asset.ownerId != owner ||
          asset.id != id ||
          asset.state != MediaAssetState.ready ||
          asset.remoteDeleted ||
          asset.processed == null ||
          (purpose != null && asset.purpose != purpose)) {
        throw const FormatException('A selected photo is unavailable.');
      }
      assets.add(asset);
    }
    return assets;
  }

  @override
  Future<void> reserveDeletion(String owner, String id) =>
      db.transaction(() async {
        await db
            .into(db.mediaDeletionGuards)
            .insert(
              MediaDeletionGuardsCompanion.insert(
                ownerId: owner,
                mediaId: id,
                token: const Uuid().v4(),
                createdAt: DateTime.now().toUtc(),
                reason: const Value('explicit'),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      });

  @override
  Future<void> finishDeletion(String owner, String id) =>
      db.transaction(() async {
        await (db.delete(db.mediaDeletionGuards)..where(
              (row) => row.ownerId.equals(owner) & row.mediaId.equals(id),
            ))
            .go();
      });

  @override
  Future<bool> deleteLocal(
    String owner,
    String id,
    Future<void> Function() action, {
    bool preserveReferences = false,
  }) => db.transaction(() async {
    if (preserveReferences && (await usedIds(owner)).contains(id)) return false;
    // The main writer lock lasts only for local file work, never HTTP.
    await action();
    return true;
  });
}
