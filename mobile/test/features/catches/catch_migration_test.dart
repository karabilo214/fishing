// Literal SQL fixtures retain the previous schema exactly.
// ignore_for_file: lines_longer_than_80_chars
import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../drift/app_database/generated/schema.dart';
import '../../drift/app_database/generated/schema_v19.dart' as v19;

void main() {
  test(
    'v19 to20 preserves private fishing; new links enforce owner/event parent',
    () async {
      final verifier = SchemaVerifier(GeneratedHelper());
      final old = await verifier.schemaAt(19);
      final connection = old.newConnection();
      final db = AppDatabase(old.newConnection());
      final oldDb = v19.DatabaseAtV19(connection);
      await oldDb.customStatement(
        "INSERT INTO fishing_sessions(owner_id,id,status,started_at,version,payload) VALUES ('guest','session','active','2026-12-03T10:00:00Z',1,'unchanged-session')",
        [],
      );
      await oldDb.customStatement(
        "INSERT INTO fishing_events(owner_id,id,session_id,version,local_ordinal,type,deleted,occurred_at,payload) VALUES ('guest','event','session',1,1,'catch',0,'2026-12-03T10:00:00Z','unchanged-event')",
        [],
      );
      await verifier.migrateAndValidate(db, 20);
      expect(
        (await db.select(db.fishingSessions).get()).single.payload,
        'unchanged-session',
      );
      expect(
        (await db.select(db.fishingEvents).get()).single.payload,
        'unchanged-event',
      );
      expect(await db.select(db.catchDetails).get(), isEmpty);
      await expectLater(
        db
            .into(db.catchPhotoLinks)
            .insert(
              CatchPhotoLinksCompanion.insert(
                ownerId: 'other',
                eventId: 'event',
                mediaId: 'photo',
                scope: 'photo',
              ),
            ),
        throwsA(isA<Exception>()),
      );
      await db.close();
    },
  );
}
