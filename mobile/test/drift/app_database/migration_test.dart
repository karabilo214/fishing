// dart format width=80
import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import 'generated/schema.dart';

import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v2.dart' as v2;
import 'generated/schema_v3.dart' as v3;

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
}
