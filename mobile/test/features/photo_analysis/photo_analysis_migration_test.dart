// SQL fixtures preserve prior private record payloads verbatim.
// ignore_for_file: lines_longer_than_80_chars
import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../drift/app_database/generated/schema.dart';
import '../../drift/app_database/generated/schema_v21.dart' as v21;

void main() {
  test(
    'v21 to current preserves photos sessions and recognition history',
    () async {
      final verifier = SchemaVerifier(GeneratedHelper());
      final schema = await verifier.schemaAt(21);
      final old = v21.DatabaseAtV21(schema.newConnection());
      await old.customStatement(
        "INSERT INTO fishing_sessions(owner_id,id,status,started_at,version,payload) VALUES ('account','session','active','2026-12-03T10:00:00Z',1,'private-session')",
      );
      await old.customStatement(
        "INSERT INTO fishing_place_photos(owner_id,id,session_id,media_id,version,deleted,payload) VALUES ('account','link','session','photo',1,0,'private-photo-source')",
      );
      await old.customStatement(
        "INSERT INTO fish_recognitions(owner_id,id,payload,updated_at) VALUES ('account','recognition','private-recognition','2026-12-03T10:00:00Z')",
      );
      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, db.schemaVersion);
      expect(
        (await db.select(db.fishingSessions).get()).single.payload,
        'private-session',
      );
      expect(
        (await db.select(db.fishingPlacePhotos).get()).single.payload,
        'private-photo-source',
      );
      expect(
        (await db.select(db.fishRecognitions).get()).single.payload,
        'private-recognition',
      );
      expect(await db.select(db.photoAnalyses).get(), isEmpty);
      await db.customStatement(
        "INSERT INTO photo_analyses(owner_id,id,payload,updated_at) VALUES ('account','analysis','private-result','2026-12-03T10:00:00Z')",
      );
      await db.clearAll();
      expect(await db.select(db.photoAnalyses).get(), isEmpty);
      expect(
        (await db.select(db.fishingPlacePhotos).get()).single.payload,
        'private-photo-source',
      );
      expect(
        (await db.select(db.fishingSessions).get()).single.payload,
        'private-session',
      );
      await db.close();
    },
  );
}
