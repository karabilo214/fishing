import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/sync_models.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:fishtactix/features/trips/data/trip_sync_handler.dart';
import 'package:fishtactix/features/trips/data/trip_wire.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = '63ba9af1-069d-4a14-b752-dc621317213a';
  const id = '34f84144-329b-4ef7-9ac4-85cc498ba331';
  late AppDatabase db;
  late SyncQueue queue;
  late TripSyncHandler handler;
  Map<String, Object?> record([int seconds = 1]) => tripWireRecord(
    TripDraft(
      id: id,
      ownerId: owner,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      plannedTravelSeconds: seconds,
    ),
  );
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    queue = SyncQueue(db);
    handler = TripSyncHandler(db);
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode({'id': owner}),
          ),
        );
  });
  tearDown(() => db.close());
  Future<OutboxData> op(Map<String, Object?> data) async {
    await queue.enqueueUpsert(
      entity: tripEntity,
      recordId: id,
      baseVersion: 1,
      data: data,
    );
    final value = (await queue.due()).last;
    await queue.markProcessing([value]);
    return value;
  }

  Future<void> seed() => handler.applyRemote(
    SyncChange(
      entity: tripEntity,
      id: id,
      version: 1,
      deleted: false,
      data: record(),
    ),
  );
  Future<TripDraftRow?> row() => db.select(db.tripDrafts).getSingleOrNull();
  test('malformed nondeleted pull cannot erase local draft', () async {
    await seed();
    await expectLater(
      handler.applyRemote(
        const SyncChange(
          entity: tripEntity,
          id: id,
          version: 2,
          deleted: false,
          data: null,
        ),
      ),
      throwsFormatException,
    );
    expect((await row())!.version, 1);
  });
  test('pull stores validated account draft and version', () async {
    await seed();
    expect((await row())!.version, 1);
    expect(
      TripDraft.fromJson(
        jsonDecode((await row())!.payload) as Map<String, Object?>,
      ).ownerId,
      owner,
    );
  });
  test(
    'applied older request preserves newer local edit and updates version',
    () async {
      await seed();
      final first = await op({
        'draft': {'planned_travel_seconds': 2},
      });
      await queue.enqueueUpsert(
        entity: tripEntity,
        recordId: id,
        baseVersion: 1,
        data: {
          'draft': {'planned_travel_seconds': 3},
        },
      );
      await db
          .update(db.tripDrafts)
          .write(
            TripDraftsCompanion(
              payload: Value(
                jsonEncode(tripFromWire(id, owner, record(3)).toJson()),
              ),
            ),
          );
      await handler.onApplied(first, 2, record(2));
      expect(
        TripDraft.fromJson(
          jsonDecode((await row())!.payload) as Map<String, Object?>,
        ).plannedTravelSeconds,
        3,
      );
      expect((await row())!.version, 2);
      expect((await queue.due()).single.data, contains('3'));
    },
  );
  test(
    'conflict combines older and newer fields with newest values winning',
    () async {
      await seed();
      final first = await op({
        'draft': {'planned_travel_seconds': 2, 'departure_date': '2026-12-03'},
      });
      await queue.enqueueUpsert(
        entity: tripEntity,
        recordId: id,
        baseVersion: 1,
        data: {
          'draft': {'planned_travel_seconds': 3},
        },
      );
      expect(await handler.onConflict(first, 5, record()), isNull);
      final pending = (await queue.due()).single;
      final merged = jsonDecode(pending.data) as Map<String, Object?>;
      expect(
        (merged['draft']! as Map<String, Object?>)['planned_travel_seconds'],
        3,
      );
      expect(
        (merged['draft']! as Map<String, Object?>)['departure_date'],
        '2026-12-03',
      );
      expect(pending.baseVersion, 5);
    },
  );
  test('newer pending delete is not resurrected by older response', () async {
    await seed();
    final first = await op({
      'draft': {'planned_travel_seconds': 2},
    });
    await queue.enqueueUpsert(
      entity: tripEntity,
      recordId: id,
      baseVersion: 1,
      data: {'deleted': true},
    );
    await db.delete(db.tripDrafts).go();
    await handler.onApplied(first, 2, record(2));
    expect(await row(), isNull);
    await handler.onConflict(first, 3, record(2));
    expect(jsonDecode((await queue.due()).single.data), {'deleted': true});
    expect(await row(), isNull);
  });
  test(
    'conflict without other pending rebases local fields over server',
    () async {
      await seed();
      final first = await op({
        'draft': {'planned_travel_seconds': 7},
      });
      expect(await handler.onConflict(first, 4, record(3)), {
        'draft': {'planned_travel_seconds': 7},
      });
      final saved = await row();
      expect(saved!.version, 4);
      expect(
        TripDraft.fromJson(jsonDecode(saved.payload) as Map<String, Object?>)
            .plannedTravelSeconds,
        7,
      );
    },
  );
  test(
    'late applied response after logout cannot restore deleted data',
    () async {
      await seed();
      final first = await op({
        'draft': {'planned_travel_seconds': 7},
      });
      await db.delete(db.syncState).go();
      await db.delete(db.outbox).go();
      await db.delete(db.tripDrafts).go();
      await handler.onApplied(first, 2, record(7));
      expect(await row(), isNull);
      expect(await handler.onConflict(first, 3, record(7)), isNull);
    },
  );
}
