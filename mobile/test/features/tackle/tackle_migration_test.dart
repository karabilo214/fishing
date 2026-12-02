import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../drift/app_database/generated/schema.dart';
import '../../drift/app_database/generated/schema_v12.dart' as v12;
import '../../drift/app_database/generated/schema_v13.dart' as v13;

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
}
