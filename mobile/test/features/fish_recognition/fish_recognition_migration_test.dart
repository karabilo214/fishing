import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../drift/app_database/generated/schema.dart';
import '../../drift/app_database/generated/schema_v15.dart' as v15;
import '../../drift/app_database/generated/schema_v16.dart' as v16;

void main() {
  test('v15 to v16 preserves private recognition and tackle records', () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    await verifier.testWithDataIntegrity(
      oldVersion: 15,
      newVersion: 16,
      createOld: v15.DatabaseAtV15.new,
      createNew: v16.DatabaseAtV16.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch
          ..insertAll(oldDb.tackleItems, const [
            v15.TackleItemsData(
              ownerId: 'guest',
              id: 'private',
              payload: '{"private":"tackle"}',
              updatedAt: '2026-12-03T00:00:00Z',
            ),
          ])
          ..insertAll(oldDb.tackleRecognitions, const [
            v15.TackleRecognitionsData(
              ownerId: 'account',
              id: 'operation',
              payload: '{"private":"proposal"}',
              updatedAt: '2026-12-03T00:00:00Z',
            ),
          ]);
      },
      validateItems: (db) async {
        expect(
          (await db.select(db.tackleItems).get()).single.payload,
          '{"private":"tackle"}',
        );
        expect(
          (await db.select(db.tackleRecognitions).get()).single.payload,
          '{"private":"proposal"}',
        );
        expect(await db.select(db.fishRecognitions).get(), isEmpty);
        expect(await db.select(db.fishRecognitionReviews).get(), isEmpty);
        expect(await db.select(db.speciesCatalogSnapshots).get(), isEmpty);
        expect(await db.select(db.speciesCatalogState).get(), isEmpty);
      },
    );
  });
}
