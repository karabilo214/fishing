import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../drift/app_database/generated/schema.dart';
import '../../drift/app_database/generated/schema_v18.dart' as v18;
import '../../drift/app_database/generated/schema_v19.dart' as v19;

void main() {
  test(
    'v18 to v19 retains private fishing sessions and other owned/public rows',
    () async {
      final verifier = SchemaVerifier(GeneratedHelper());
      await verifier.testWithDataIntegrity(
        oldVersion: 18,
        newVersion: 19,
        createOld: v18.DatabaseAtV18.new,
        createNew: v19.DatabaseAtV19.new,
        openTestedDatabase: AppDatabase.new,
        createItems: (batch, db) {
          batch
            ..insertAll(db.fishingSessions, const [
              v18.FishingSessionsData(
                ownerId: 'guest',
                id: 'private-session',
                status: 'active',
                payload: 'private immutable snapshot',
                version: 1,
                startedAt: '2026-12-03T00:00:00Z',
              ),
            ])
            ..insertAll(db.tackleItems, const [
              v18.TackleItemsData(
                ownerId: 'guest',
                id: 'private-tackle',
                payload: 'private inventory',
                updatedAt: '2026-12-03T00:00:00Z',
              ),
            ])
            ..insertAll(db.speciesCatalogState, const [
              v18.SpeciesCatalogStateData(
                key: 'active_snapshot',
                value: 'public species',
              ),
            ]);
        },
        validateItems: (db) async {
          expect(
            (await db.select(db.fishingSessions).get()).single.payload,
            'private immutable snapshot',
          );
          expect(
            (await db.select(db.tackleItems).get()).single.payload,
            'private inventory',
          );
          expect(
            (await db.select(db.speciesCatalogState).get()).single.value,
            'public species',
          );
          expect(await db.select(db.fishingEvents).get(), isEmpty);
        },
      );
    },
  );
}
