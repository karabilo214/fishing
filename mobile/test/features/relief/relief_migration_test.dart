import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../drift/app_database/generated/schema.dart';
import '../../drift/app_database/generated/schema_v24.dart' as v24;
import '../../drift/app_database/generated/schema_v25.dart' as v25;
import '../../drift/app_database/generated/schema_v26.dart' as v26;

void main() {
  test(
    'v24 to v26 preserves private history while adding the public relief cache',
    () async {
      await SchemaVerifier(GeneratedHelper()).testWithDataIntegrity(
        oldVersion: 24,
        newVersion: 26,
        createOld: v24.DatabaseAtV24.new,
        createNew: v26.DatabaseAtV26.new,
        openTestedDatabase: AppDatabase.new,
        createItems: (batch, db) {
          batch
            ..insertAll(db.syncState, const [
              v24.SyncStateData(key: 'account', value: 'private-account'),
            ])
            ..insertAll(db.fishingSessions, const [
              v24.FishingSessionsData(
                ownerId: 'guest',
                id: 'private-session',
                status: 'completed',
                payload: 'private fishing history',
                version: 1,
                startedAt: '2026-12-03T10:00:00Z',
              ),
            ]);
        },
        validateItems: (db) async {
          expect(
            (await db.select(db.syncState).get()).single.value,
            'private-account',
          );
          expect(
            (await db.select(db.fishingSessions).get()).single.payload,
            'private fishing history',
          );
          expect(await db.select(db.reliefSnapshotCaches).get(), isEmpty);
        },
      );
    },
  );
  test('v25 to v26 preserves relief scope and private data', () async {
    final now = DateTime.utc(2026, 12, 4);
    await SchemaVerifier(GeneratedHelper()).testWithDataIntegrity(
      oldVersion: 25,
      newVersion: 26,
      createOld: v25.DatabaseAtV25.new,
      createNew: v26.DatabaseAtV26.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, db) {
        batch
          ..insertAll(db.reliefSnapshotCaches, [
            v25.ReliefSnapshotCachesData(
              waterbodyId: 'body',
              datasetId: 'source',
              payload: 'old-payload',
              payloadSha256: 'old-hash',
              checkedAt: now.toIso8601String(),
            ),
          ])
          ..insertAll(db.syncState, const [
            v25.SyncStateData(key: 'account', value: 'private-account'),
          ]);
      },
      validateItems: (db) async {
        final row = (await db.select(db.reliefSnapshotCaches).get()).single;
        expect(row.scopeKey, 'waterbody');
        expect(row.payload, 'old-payload');
        expect(row.payloadSha256, 'old-hash');
        expect(row.checkedAt, now.toIso8601String());
        expect(
          (await db.select(db.syncState).get()).single.value,
          'private-account',
        );
        await db
            .into(db.reliefSnapshotCaches)
            .insert(
              v26.ReliefSnapshotCachesCompanion.insert(
                waterbodyId: 'body',
                datasetId: 'source',
                scopeKey: const Value('survey'),
                payload: 'new',
                payloadSha256: 'hash',
                checkedAt: now.toIso8601String(),
              ),
            );
        expect(await db.select(db.reliefSnapshotCaches).get(), hasLength(2));
      },
    );
  });
}
