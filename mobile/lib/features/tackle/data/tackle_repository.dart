import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

const tackleEntity = 'tackle';
final tackleOwnerProvider = Provider<String?>(
  (ref) => ref.watch(mediaOwnerContextProvider).ownerId,
);
final tackleRepositoryProvider = Provider<TackleRepository>(
  (ref) => TackleRepository(
    ref.watch(appDatabaseProvider),
    isOwner: (owner) => ref.read(mediaOwnerContextProvider).ownerId == owner,
    epoch: () => ref.read(mediaOwnerContextProvider).sessionEpoch,
  ),
);
// The explicit family arguments define its public type.
// ignore: specify_nonobvious_property_types
final tackleItemsProvider = StreamProvider.autoDispose
    .family<List<TackleItem>, String>((ref, owner) {
      ref.watch(mediaOwnerContextProvider);
      return ref.watch(tackleRepositoryProvider).watchAll(owner);
    });

// The explicit family arguments define the provider type.
// ignore: specify_nonobvious_property_types
final tackleMediaIntentsProvider = StreamProvider.autoDispose
    .family<List<TackleMediaIntentRow>, String>((ref, owner) {
      final access = ref.watch(mediaOwnerContextProvider);
      if (access.ownerId != owner) return Stream.value([]);
      final db = ref.watch(appDatabaseProvider);
      return (db.select(
        db.tackleMediaIntents,
      )..where((row) => row.ownerId.equals(owner))).watch().map(
        (rows) =>
            ref.read(mediaOwnerContextProvider).ownerId == owner &&
                ref.read(mediaOwnerContextProvider).sessionEpoch ==
                    access.sessionEpoch
            ? rows
            : [],
      );
    });

class TackleRepository {
  const new(
    this.db, {
    required this.isOwner,
    required this.epoch,
    this.onChanged,
  });
  final AppDatabase db;
  final bool Function(String) isOwner;
  final int Function() epoch;
  final void Function()? onChanged;
  TackleItem? decode(TackleItemRow row) {
    try {
      final item = TackleItem.fromJson(
        jsonDecode(row.payload) as Map<String, Object?>,
      );
      return item.id == row.id && item.ownerId == row.ownerId ? item : null;
    } on Object {
      return null;
    }
  }

  Future<bool> authorised(String owner) async {
    if (!isOwner(owner)) return false;
    final rows =
        await (db.select(db.syncState)..where(
              (row) =>
                  row.key.isIn(['account', 'guest_mode', 'session_ending']),
            ))
            .get();
    if (!isOwner(owner)) return false;
    final values = {for (final row in rows) row.key: row.value};
    if (values['session_ending'] != null) return false;
    if (owner == guestUserId) {
      return values['account'] == null && values['guest_mode'] == '1';
    }
    try {
      final account = jsonDecode(values['account'] ?? 'null');
      return account is Map && account['id'] == owner;
    } on FormatException {
      return false;
    }
  }

  Stream<List<TackleItem>> watchAll(String owner) {
    final captured = epoch();
    return (db.select(db.tackleItems)
          ..where((row) => row.ownerId.equals(owner))
          ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)]))
        .watch()
        .asyncMap(
          (rows) async => await authorised(owner) && captured == epoch()
              ? [
                  for (final row in rows)
                    if (decode(row) case final TackleItem item) item,
                ]
              : [],
        );
  }

  Stream<TackleItem?> watch(String owner, String id) {
    final captured = epoch();
    return (db.select(db.tackleItems)
          ..where((row) => row.ownerId.equals(owner) & row.id.equals(id)))
        .watchSingleOrNull()
        .asyncMap(
          (row) async =>
              await authorised(owner) && captured == epoch() && row != null
              ? decode(row)
              : null,
        );
  }

  Future<bool> create(TackleItem item) {
    final captured = epoch();
    return db.transaction(() async {
      if (!await authorised(item.ownerId) || captured != epoch()) return false;
      final existing =
          await (db.select(db.tackleItems)..where(
                (row) =>
                    row.ownerId.equals(item.ownerId) & row.id.equals(item.id),
              ))
              .getSingleOrNull();
      if (existing != null || captured != epoch()) return false;
      await _write(item, null, null);
      if (captured != epoch() || !isOwner(item.ownerId)) {
        throw const FormatException('Tackle session changed.');
      }
      return true;
    });
  }

  Future<bool> update(
    String owner,
    String id,
    TackleItem? Function(TackleItem) change,
  ) {
    final captured = epoch();
    return db.transaction(() async {
      if (!await authorised(owner) || captured != epoch()) return false;
      final row =
          await (db.select(db.tackleItems)
                ..where((row) => row.ownerId.equals(owner) & row.id.equals(id)))
              .getSingleOrNull();
      final previous = row == null ? null : decode(row);
      if (previous == null || captured != epoch()) return false;
      final updated = change(previous);
      if (updated == null || captured != epoch()) return false;
      if (updated.id != id || updated.ownerId != owner) {
        throw ArgumentError('Tackle identity cannot change.');
      }
      await _write(updated, row!.version, previous);
      if (captured != epoch() || !isOwner(owner)) {
        throw const FormatException('Tackle session changed.');
      }
      return true;
    });
  }

  Future<void> _write(TackleItem item, int? version, TackleItem? old) async {
    final deleting = await pendingDeletePhotos(item.ownerId);
    if (item.photoIds.any(
      (id) => !(old?.photoIds.contains(id) ?? false) && deleting.contains(id),
    )) {
      throw const FormatException('A selected photo is pending deletion.');
    }
    await db
        .into(db.tackleItems)
        .insertOnConflictUpdate(
          TackleItemsCompanion.insert(
            ownerId: item.ownerId,
            id: item.id,
            payload: jsonEncode(item.toJson()),
            version: Value(version),
            updatedAt: item.updatedAt,
          ),
        );
    if (item.ownerId != guestUserId) {
      final changes = {
        for (final entry in item.toWire().entries)
          if (old == null ||
              jsonEncode(old.data[entry.key]) != jsonEncode(entry.value))
            entry.key: entry.value,
      };
      if (changes.isNotEmpty) {
        await SyncQueue(db).enqueueUpsert(
          entity: tackleEntity,
          recordId: item.id,
          baseVersion: version,
          data: changes,
        );
      }
    }
    // Only the latest attachment selection may schedule future photo uploads.
    await (db.delete(db.tackleMediaIntents)..where(
          (row) =>
              row.ownerId.equals(item.ownerId) &
              row.tackleId.equals(item.id) &
              row.action.equals('upload'),
        ))
        .go();
    if (item.ownerId != guestUserId && item.photoIds.isNotEmpty) {
      await db
          .into(db.tackleMediaIntents)
          .insert(
            TackleMediaIntentsCompanion.insert(
              id: const Uuid().v4(),
              ownerId: item.ownerId,
              tackleId: item.id,
              action: 'upload',
              photoIds: jsonEncode(item.photoIds),
              payload: '{}',
              state: 'pending',
              createdAt: DateTime.now().toUtc(),
            ),
          );
    }
    onChanged?.call();
  }

  Future<Set<String>> pendingDeletePhotos(String owner) async {
    final intents =
        await (db.select(db.tackleMediaIntents)..where(
              (row) => row.ownerId.equals(owner) & row.action.equals('delete'),
            ))
            .get();
    return {
      for (final row
          in await db
              .customSelect(
                'SELECT media_id FROM media_deletion_guards WHERE owner_id = ?',
                variables: [Variable.withString(owner)],
              )
              .get())
        row.read<String>('media_id'),
      for (final row in intents)
        ...(jsonDecode(row.photoIds) as List).cast<String>(),
    };
  }

  Future<bool> delete(String owner, String id, {required bool deletePhotos}) {
    final captured = epoch();
    return db.transaction(() async {
      if (!await authorised(owner) || captured != epoch()) return false;
      final row =
          await (db.select(db.tackleItems)
                ..where((row) => row.ownerId.equals(owner) & row.id.equals(id)))
              .getSingleOrNull();
      if (row == null || captured != epoch()) return false;
      final item = decode(row);
      final others =
          await (db.select(db.tackleItems)..where(
                (entry) =>
                    entry.ownerId.equals(owner) & entry.id.isNotValue(id),
              ))
              .get();
      final shared = {
        for (final other in others)
          if (decode(other) case final TackleItem value) ...value.photoIds,
        for (final row
            in await db
                .customSelect(
                  'SELECT media_id FROM catch_photo_links WHERE owner_id = ?',
                  variables: [Variable.withString(owner)],
                )
                .get())
          row.read<String>('media_id'),
        for (final row
            in await (db.select(db.fishingPlacePhotos)..where(
                  (r) => r.ownerId.equals(owner) & r.deleted.equals(false),
                ))
                .get())
          row.mediaId,
      };
      final candidates = deletePhotos
          ? (item?.photoIds ?? <String>[])
                .where((photo) => !shared.contains(photo))
                .toList()
          : <String>[];
      if (candidates.isNotEmpty) {
        await db
            .into(db.tackleMediaIntents)
            .insert(
              TackleMediaIntentsCompanion.insert(
                id: const Uuid().v4(),
                ownerId: owner,
                tackleId: id,
                action: 'delete',
                photoIds: jsonEncode(candidates),
                payload: '{}',
                state: owner == guestUserId ? 'ready' : 'awaiting_server',
                createdAt: DateTime.now().toUtc(),
              ),
            );
      }
      if (owner != guestUserId) {
        await SyncQueue(db).enqueueUpsert(
          entity: tackleEntity,
          recordId: id,
          baseVersion: row.version,
          data: {
            'deleted': true,
            'delete_photos': deletePhotos,
            'delete_photo_ids': candidates,
          },
        );
      }
      await (db.delete(db.tackleMediaIntents)..where(
            (entry) =>
                entry.ownerId.equals(owner) &
                entry.tackleId.equals(id) &
                entry.action.equals('upload'),
          ))
          .go();
      await (db.delete(
        db.tackleItems,
      )..where((row) => row.ownerId.equals(owner) & row.id.equals(id))).go();
      if (captured != epoch() || !isOwner(owner)) {
        throw const FormatException('Tackle session changed.');
      }
      onChanged?.call();
      return true;
    });
  }
}
