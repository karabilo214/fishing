// dart format width=80
import 'package:drift/drift.dart' hide isNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import 'generated/schema.dart';

import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v10.dart' as v10;
import 'generated/schema_v11.dart' as v11;
import 'generated/schema_v12.dart' as v12;
import 'generated/schema_v2.dart' as v2;
import 'generated/schema_v3.dart' as v3;
import 'generated/schema_v4.dart' as v4;
import 'generated/schema_v5.dart' as v5;
import 'generated/schema_v6.dart' as v6;
import 'generated/schema_v9.dart' as v9;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('simple database migrations', () {
    // These simple tests verify all possible schema updates with a simple (no
    // data) migration. This is a quick way to ensure that written database
    // migrations properly alter the schema.
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('from $fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('to $toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = AppDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  test('migration from v1 to v2 keeps the user data', () async {
    const state = [v1.SyncStateData(key: 'account', value: '{}')];
    const profiles = [
      v1.ProfilesData(
        userId: 'u1',
        publicId: 'RT3NHA',
        nickname: 'Angler',
        fishingMethods: '["spinning"]',
        version: 3,
      ),
    ];
    const preferences = [
      v1.PreferencesData(
        userId: 'u1',
        lengthUnit: 'm',
        distanceUnit: 'km',
        weightUnit: 'kg',
        temperatureUnit: 'c',
        speedUnit: 'm_s',
        pressureUnit: 'mmhg',
        version: 2,
      ),
    ];

    await verifier.testWithDataIntegrity(
      oldVersion: 1,
      newVersion: 2,
      createOld: v1.DatabaseAtV1.new,
      createNew: v2.DatabaseAtV2.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch
          ..insertAll(oldDb.syncState, state)
          ..insertAll(oldDb.profiles, profiles)
          ..insertAll(oldDb.preferences, preferences);
      },
      validateItems: (newDb) async {
        expect(
          (await newDb.select(newDb.syncState).get()).single.key,
          'account',
        );
        final profile = (await newDb.select(newDb.profiles).get()).single;
        expect(profile.publicId, 'RT3NHA');
        expect(profile.version, 3);
        final units = (await newDb.select(newDb.preferences).get()).single;
        expect(units.pressureUnit, 'mmhg');
        expect(await newDb.select(newDb.weatherSnapshots).get(), isEmpty);
      },
    );
  });

  test('migration from v2 to v3 keeps the saved weather', () async {
    const weather = [
      v2.WeatherSnapshotsData(
        kind: 'forecast',
        latitude: 61.5,
        longitude: 24,
        payload: '{}',
        fetchedAt: '2026-11-30T10:00:00.000Z',
      ),
    ];

    await verifier.testWithDataIntegrity(
      oldVersion: 2,
      newVersion: 3,
      createOld: v2.DatabaseAtV2.new,
      createNew: v3.DatabaseAtV3.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) =>
          batch.insertAll(oldDb.weatherSnapshots, weather),
      validateItems: (newDb) async {
        final saved = (await newDb.select(newDb.weatherSnapshots).get()).single;
        expect(saved.kind, 'forecast');
        expect(saved.latitude, 61.5);
        expect(await newDb.select(newDb.waterbodyCards).get(), isEmpty);
      },
    );
  });

  test('migration from v3 to v4 keeps the saved waterbodies', () async {
    const cards = [
      v3.WaterbodyCardsData(
        id: 'w1',
        name: 'Kyyvesi',
        outline: '{}',
        minLatitude: 61,
        minLongitude: 27,
        maxLatitude: 62,
        maxLongitude: 28,
        depths: '{}',
        fetchedAt: '2026-11-30T10:00:00.000Z',
        viewedAt: '2026-11-30T10:00:00.000Z',
      ),
    ];

    await verifier.testWithDataIntegrity(
      oldVersion: 3,
      newVersion: 4,
      createOld: v3.DatabaseAtV3.new,
      createNew: v4.DatabaseAtV4.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) =>
          batch.insertAll(oldDb.waterbodyCards, cards),
      validateItems: (newDb) async {
        final card = (await newDb.select(newDb.waterbodyCards).get()).single;
        expect(card.name, 'Kyyvesi');
        expect(card.details, isNull);
        expect(card.weather, isNull);
      },
    );
  });

  test('migration from v4 to v5 keeps the saved waterbodies', () async {
    const cards = [
      v4.WaterbodyCardsData(
        id: 'w1',
        name: 'Kyyvesi',
        outline: '{}',
        minLatitude: 61,
        minLongitude: 27,
        maxLatitude: 62,
        maxLongitude: 28,
        depths: '{}',
        fetchedAt: '2026-11-30T10:00:00.000Z',
        viewedAt: '2026-11-30T10:00:00.000Z',
      ),
    ];

    await verifier.testWithDataIntegrity(
      oldVersion: 4,
      newVersion: 5,
      createOld: v4.DatabaseAtV4.new,
      createNew: v5.DatabaseAtV5.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) =>
          batch.insertAll(oldDb.waterbodyCards, cards),
      validateItems: (newDb) async {
        expect(
          (await newDb.select(newDb.waterbodyCards).get()).single.name,
          'Kyyvesi',
        );
        expect(await newDb.select(newDb.favoriteWaterbodies).get(), isEmpty);
      },
    );
  });

  test('migration from v5 to v6 keeps the saved nearby waterbodies', () async {
    const snapshots = [
      v5.WeatherSnapshotsData(
        kind: 'nearby_waterbodies',
        latitude: 61,
        longitude: 24,
        payload: '{"items":[]}',
        fetchedAt: '2026-12-01T09:00:00.000Z',
      ),
    ];

    await verifier.testWithDataIntegrity(
      oldVersion: 5,
      newVersion: 6,
      createOld: v5.DatabaseAtV5.new,
      createNew: v6.DatabaseAtV6.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) =>
          batch.insertAll(oldDb.weatherSnapshots, snapshots),
      validateItems: (newDb) async {
        expect(
          (await newDb.select(newDb.weatherSnapshots).get()).single.kind,
          'nearby_waterbodies',
        );
        expect(await newDb.select(newDb.cachedImages).get(), isEmpty);
      },
    );
  });

  test('migration v9 to v10 preserves existing private data '
      'and creates empty AI tables', () async {
    await verifier.testWithDataIntegrity(
      oldVersion: 9,
      newVersion: 10,
      createOld: v9.DatabaseAtV9.new,
      createNew: v10.DatabaseAtV10.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) => batch.insertAll(oldDb.syncState, const [
        v9.SyncStateData(key: 'account', value: '{}'),
      ]),
      validateItems: (newDb) async {
        expect(
          (await newDb.select(newDb.syncState).get()).single.key,
          'account',
        );
        expect(
          await newDb.select(newDb.recommendationSnapshots).get(),
          isEmpty,
        );
        expect(await newDb.select(newDb.recommendationRequests).get(), isEmpty);
      },
    );
  });
  test('migration v10 to v11 preserves AI requests '
      'and creates private route storage', () async {
    await verifier.testWithDataIntegrity(
      oldVersion: 10,
      newVersion: 11,
      createOld: v10.DatabaseAtV10.new,
      createNew: v11.DatabaseAtV11.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch
          ..insertAll(oldDb.syncState, const [
            v10.SyncStateData(key: 'account', value: '{}'),
          ])
          ..insertAll(oldDb.recommendationRequests, const [
            v10.RecommendationRequestsData(
              userId: 'owner',
              scopeKey: 'context',
              requestKey: 'durable-key',
              phase: 'waiting',
              updatedAt: '2026-12-02T12:00:00.000Z',
            ),
          ]);
      },
      validateItems: (newDb) async {
        final request =
            (await newDb.select(newDb.recommendationRequests).get()).single;
        expect(request.requestKey, 'durable-key');
        expect(request.phase, 'waiting');
        expect(
          await newDb.select(newDb.waterbodyTravelSnapshots).get(),
          isEmpty,
        );
      },
    );
  });
  test(
    'migration v11 to v12 preserves private routes and guest session',
    () async {
      await verifier.testWithDataIntegrity(
        oldVersion: 11,
        newVersion: 12,
        createOld: v11.DatabaseAtV11.new,
        createNew: v12.DatabaseAtV12.new,
        openTestedDatabase: AppDatabase.new,
        createItems: (batch, oldDb) {
          batch
            ..insertAll(oldDb.syncState, const [
              v11.SyncStateData(key: 'guest_mode', value: '1'),
            ])
            ..insertAll(oldDb.waterbodyTravelSnapshots, const [
              v11.WaterbodyTravelSnapshotsData(
                ownerId: 'guest',
                contextKey: 'private-context',
                waterbodyId: 'lake',
                payload: '{"route":null}',
                fetchedAt: '2026-12-02T12:00:00.000Z',
              ),
            ]);
        },
        validateItems: (newDb) async {
          expect((await newDb.select(newDb.syncState).get()).single.value, '1');
          expect(
            (await newDb.select(newDb.waterbodyTravelSnapshots).get())
                .single
                .payload,
            '{"route":null}',
          );
          expect(await newDb.select(newDb.tripDrafts).get(), isEmpty);
          expect(await newDb.select(newDb.tripFactSnapshots).get(), isEmpty);
        },
      );
    },
  );
}
