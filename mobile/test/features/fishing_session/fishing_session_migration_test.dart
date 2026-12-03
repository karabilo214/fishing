import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../drift/app_database/generated/schema.dart';
import '../../drift/app_database/generated/schema_v17.dart' as v17;
import '../../drift/app_database/generated/schema_v18.dart' as v18;

void main() {
  test(
    'v17 to v18 preserves private inventory and public catalogues',
    () async {
      final verifier = SchemaVerifier(GeneratedHelper());
      await verifier.testWithDataIntegrity(
        oldVersion: 17,
        newVersion: 18,
        createOld: v17.DatabaseAtV17.new,
        createNew: v18.DatabaseAtV18.new,
        openTestedDatabase: AppDatabase.new,
        createItems: (batch, db) {
          batch
            ..insertAll(db.syncState, const [
              v17.SyncStateData(key: 'account', value: 'private account'),
            ])
            ..insertAll(db.tackleItems, const [
              v17.TackleItemsData(
                ownerId: 'guest',
                id: 'private',
                payload: 'private inventory',
                updatedAt: '2026-12-03T00:00:00Z',
              ),
            ])
            ..insertAll(db.tackleCategoryCatalogs, const [
              v17.TackleCategoryCatalogsData(
                key: 'active',
                payload: 'public categories',
                fetchedAt: '2026-12-03T00:00:00Z',
              ),
            ])
            ..insertAll(db.speciesCatalogState, const [
              v17.SpeciesCatalogStateData(
                key: 'active_snapshot',
                value: 'public species',
              ),
            ]);
        },
        validateItems: (db) async {
          expect(
            (await db.select(db.syncState).get()).single.value,
            'private account',
          );
          expect(
            (await db.select(db.tackleItems).get()).single.payload,
            'private inventory',
          );
          expect(
            (await db.select(db.tackleCategoryCatalogs).get()).single.payload,
            'public categories',
          );
          expect(
            (await db.select(db.speciesCatalogState).get()).single.value,
            'public species',
          );
          expect(await db.select(db.fishingSessions).get(), isEmpty);
        },
      );
    },
  );
}
