import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';
import 'package:uuid/uuid.dart';

/// Private tackle moves only after explicit consent to transfer guest data.
/// Identity collisions abort the entire transfer without replacing either copy.
class TackleGuestData implements GuestDataHandler {
  const new(this.db);
  final AppDatabase db;

  @override
  Future<void> prepare() async {}

  @override
  Future<bool> hasData() async =>
      (await (db.select(db.tackleItems)
                ..where((r) => r.ownerId.equals(guestUserId))
                ..limit(1))
              .get())
          .isNotEmpty;

  @override
  Future<void> transferTo(String userId) => db.transaction(() async {
    final rows = await (db.select(
      db.tackleItems,
    )..where((r) => r.ownerId.equals(guestUserId))).get();
    // Validate every target before adopting records or creating sync work.
    for (final row in rows) {
      final target =
          await (db.select(db.tackleItems)..where(
                (entry) =>
                    entry.ownerId.equals(userId) & entry.id.equals(row.id),
              ))
              .getSingleOrNull();
      if (target != null) {
        throw const FormatException('Guest tackle identity conflict.');
      }
    }
    for (final row in rows) {
      final payload = jsonDecode(row.payload) as Map<String, Object?>;
      if (payload['owner_id'] != guestUserId || payload['id'] != row.id) {
        throw const FormatException('Invalid guest tackle identity.');
      }
      payload['owner_id'] = userId;
      await db
          .into(db.tackleItems)
          .insert(
            row
                .toCompanion(true)
                .copyWith(
                  ownerId: Value(userId),
                  payload: Value(jsonEncode(payload)),
                ),
          );
      final draft = TackleItem.fromJson(payload);
      if (draft.photoIds.isNotEmpty) {
        await db
            .into(db.tackleMediaIntents)
            .insert(
              TackleMediaIntentsCompanion.insert(
                id: const Uuid().v4(),
                ownerId: userId,
                tackleId: draft.id,
                action: 'upload',
                photoIds: jsonEncode(draft.photoIds),
                payload: '{}',
                state: 'pending',
                createdAt: DateTime.now().toUtc(),
              ),
            );
      }
      await SyncQueue(db).enqueueUpsert(
        entity: tackleEntity,
        recordId: row.id,
        baseVersion: null,
        data: draft.toWire(),
      );
    }
    await (db.update(db.tackleMediaIntents)
          ..where((row) => row.ownerId.equals(guestUserId)))
        .write(TackleMediaIntentsCompanion(ownerId: Value(userId)));
    await discard();
  });

  @override
  Future<void> discard() => db.transaction(() async {
    await (db.delete(
      db.tackleMediaIntents,
    )..where((row) => row.ownerId.equals(guestUserId))).go();
    await (db.delete(
      db.tackleItems,
    )..where((r) => r.ownerId.equals(guestUserId))).go();
  });
}
