import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../drift/app_database/generated/schema.dart';
import '../../drift/app_database/generated/schema_v7.dart' as v7;
import '../../drift/app_database/generated/schema_v8.dart' as v8;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  test(
    'v7 feedback becomes base seconds without changing frozen forecasts',
    () async {
      final verifier = SchemaVerifier(GeneratedHelper());
      final at = DateTime.utc(2026, 12);
      final records = [
        v7.ActivityChecksData(
          id: 'completed',
          ownerId: 'guest',
          waterbodyId: 'lake',
          species: 'Esox lucius',
          modelVersion: 'frozen-version',
          inputs: '{"water_temperature":290}',
          prediction: '{"index":63}',
          createdAt: at.toIso8601String(),
          observedCount: 0,
          durationMinutes: 60,
          reportedAt: at.add(const Duration(hours: 1)).toIso8601String(),
        ),
        v7.ActivityChecksData(
          id: 'pending',
          ownerId: 'guest',
          waterbodyId: 'lake',
          species: 'Esox lucius',
          modelVersion: 'frozen-version',
          inputs: '{}',
          prediction: '{"index":50}',
          createdAt: at.toIso8601String(),
        ),
      ];
      await verifier.testWithDataIntegrity(
        oldVersion: 7,
        newVersion: 8,
        createOld: v7.DatabaseAtV7.new,
        createNew: v8.DatabaseAtV8.new,
        openTestedDatabase: AppDatabase.new,
        createItems: (batch, old) =>
            batch.insertAll(old.activityChecks, records),
        validateItems: (db) async {
          final rows = await db.select(db.activityChecks).get();
          final done = rows.singleWhere((r) => r.id == 'completed');
          expect(done.durationSeconds, 3600);
          expect(done.observedCount, 0);
          expect(done.inputs, records.first.inputs);
          expect(done.prediction, records.first.prediction);
          expect(done.modelVersion, records.first.modelVersion);
          expect(
            rows.singleWhere((r) => r.id == 'pending').durationSeconds,
            null,
          );
        },
      );
    },
  );
}
