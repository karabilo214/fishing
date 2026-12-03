import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../drift/app_database/generated/schema.dart';
import '../../drift/app_database/generated/schema_v16.dart' as v16;
import '../../drift/app_database/generated/schema_v17.dart' as v17;

void main() {
  test(
    'v16 to v17 preserves V1 public snapshot and private owner data',
    () async {
      final verifier = SchemaVerifier(GeneratedHelper());
      await verifier.testWithDataIntegrity(
        oldVersion: 16,
        newVersion: 17,
        createOld: v16.DatabaseAtV16.new,
        createNew: v17.DatabaseAtV17.new,
        openTestedDatabase: AppDatabase.new,
        createItems: (batch, db) {
          batch
            ..insertAll(db.syncState, const [
              v16.SyncStateData(key: 'account', value: 'private'),
            ])
            ..insertAll(db.tackleItems, const [
              v16.TackleItemsData(
                ownerId: 'guest',
                id: 'private-tackle',
                payload: 'private inventory',
                updatedAt: '2026-12-03T00:00:00Z',
              ),
            ])
            ..insertAll(db.speciesCatalogState, const [
              v16.SpeciesCatalogStateData(key: 'active_snapshot', value: 'v1'),
            ])
            ..insertAll(db.speciesTaxa, const [
              v16.SpeciesTaxaData(
                snapshotId: 'v1',
                id: 'fish',
                payload: '{"schema":"v1"}',
                searchText: 'original alias',
              ),
            ]);
        },
        validateItems: (db) async {
          expect((await db.select(db.syncState).get()).single.value, 'private');
          expect(
            (await db.select(db.speciesCatalogState).get()).single.value,
            'v1',
          );
          expect(
            (await db.select(db.speciesTaxa).get()).single.searchText,
            'original alias',
          );
          expect(
            (await db.select(db.tackleItems).get()).single.payload,
            'private inventory',
          );
          expect(await db.select(db.tackleCategoryCatalogs).get(), isEmpty);
        },
      );
    },
  );
}
