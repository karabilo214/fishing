import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../drift/app_database/generated/schema.dart';
import '../../drift/app_database/generated/schema_v12.dart' as v12;
import '../../drift/app_database/generated/schema_v13.dart' as v13;
import '../../drift/app_database/generated/schema_v14.dart' as v14;

void main() {
  test('v12 to v13 preserves private trip and guest identity', () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    await verifier.testWithDataIntegrity(
      oldVersion: 12,
      newVersion: 13,
      createOld: v12.DatabaseAtV12.new,
      createNew: v13.DatabaseAtV13.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch
          ..insertAll(oldDb.syncState, const [
            v12.SyncStateData(key: 'guest_mode', value: '1'),
          ])
          ..insertAll(oldDb.tripDrafts, const [
            v12.TripDraftsData(
              ownerId: 'guest',
              id: 'private-trip',
              payload: '{"private":"retained"}',
              updatedAt: '2026-12-02T12:00:00.000Z',
            ),
          ]);
      },
      validateItems: (db) async {
        expect(
          (await db.select(db.tripDrafts).get()).single.payload,
          '{"private":"retained"}',
        );
        expect((await db.select(db.syncState).get()).single.value, '1');
        expect(await db.select(db.tackleItems).get(), isEmpty);
        expect(await db.select(db.tackleMediaIntents).get(), isEmpty);
      },
    );
  });
  test(
    'v13 to v14 preserves tackle and unfinished photo deletion intent',
    () async {
      final verifier = SchemaVerifier(GeneratedHelper());
      await verifier.testWithDataIntegrity(
        oldVersion: 13,
        newVersion: 14,
        createOld: v13.DatabaseAtV13.new,
        createNew: v14.DatabaseAtV14.new,
        openTestedDatabase: AppDatabase.new,
        createItems: (batch, oldDb) {
          batch
            ..insertAll(oldDb.tackleItems, const [
              v13.TackleItemsData(
                ownerId: 'guest',
                id: 'gear',
                payload: '{"private":"gear"}',
                updatedAt: '2026-12-02T12:00:00.000Z',
              ),
            ])
            ..insertAll(oldDb.tackleMediaIntents, const [
              v13.TackleMediaIntentsData(
                id: 'intent',
                ownerId: 'guest',
                tackleId: 'gear',
                action: 'delete',
                photoIds: '["private-photo"]',
                payload: '{"base_version":3}',
                state: 'awaiting_media',
                createdAt: '2026-12-02T12:00:00.000Z',
              ),
            ]);
        },
        validateItems: (db) async {
          expect(
            (await db.select(db.tackleItems).get()).single.payload,
            '{"private":"gear"}',
          );
          final intent = (await db.select(db.tackleMediaIntents).get()).single;
          expect(intent.state, 'awaiting_media');
          expect(intent.payload, '{"base_version":3}');
          expect(await db.select(db.tackleRecognitions).get(), isEmpty);
        },
      );
    },
  );
}
