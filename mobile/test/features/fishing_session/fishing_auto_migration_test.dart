// SQL fixtures preserve the exact v20 private record shape.
// ignore_for_file: lines_longer_than_80_chars
import 'package:drift_dev/api/migrations_native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../drift/app_database/generated/schema.dart';
import '../../drift/app_database/generated/schema_v20.dart' as v20;

void main() {
  test('v20 to21 preserves sessions events catches photos and deletion gates without inventing evidence', () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    final schema = await verifier.schemaAt(20);
    final old = v20.DatabaseAtV20(schema.newConnection());
    await old.customStatement(
      "INSERT INTO fishing_sessions(owner_id,id,status,started_at,version,payload) VALUES ('guest','session','active','2026-12-03T10:00:00Z',1,'private-session')",
    );
    await old.customStatement(
      "INSERT INTO fishing_events(owner_id,id,session_id,version,local_ordinal,type,deleted,occurred_at,payload) VALUES ('guest','event','session',1,1,'catch',0,'2026-12-03T10:00:00Z','private-event')",
    );
    await old.customStatement(
      "INSERT INTO catch_details(owner_id,event_id,session_id,version,deleted,payload,created_at,updated_at) VALUES ('guest','event','session',1,0,'private-catch','2026-12-03T10:00:00Z','2026-12-03T10:00:00Z')",
    );
    await old.customStatement(
      "INSERT INTO catch_photo_links(owner_id,event_id,media_id,scope) VALUES ('guest','event','photo','both')",
    );
    await old.customStatement(
      "INSERT INTO media_deletion_guards(owner_id,media_id,token,created_at) VALUES ('guest','other-photo','stable-token','2026-12-03T10:00:00Z')",
    );
    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 21);
    expect(
      (await db.select(db.fishingSessions).get()).single.payload,
      'private-session',
    );
    expect(
      (await db.select(db.fishingEvents).get()).single.payload,
      'private-event',
    );
    expect(
      (await db.select(db.catchDetails).get()).single.payload,
      'private-catch',
    );
    expect((await db.select(db.catchPhotoLinks).get()).single.scope, 'both');
    expect(
      (await db.select(db.mediaDeletionGuards).get()).single.token,
      'stable-token',
    );
    expect(await db.select(db.fishingCompletionEvidence).get(), isEmpty);
    expect(await db.select(db.fishingAutoPreferences).get(), isEmpty);
    await db.close();
  });
}
