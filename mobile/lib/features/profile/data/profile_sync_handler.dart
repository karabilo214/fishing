import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/sync/sync_engine.dart';
import 'package:fishtactix/core/sync/sync_entity_handler.dart';
import 'package:fishtactix/core/sync/sync_models.dart';

/// Profile sync. Conflict policy: take the server state and re-apply the
/// fields the user changed on this device on top of it (field-level
/// last-writer-wins); other fields keep the server's values.
class ProfileSyncHandler implements SyncEntityHandler {
  const new(this._db);

  final AppDatabase _db;

  @override
  String get entity => 'profile';

  @override
  Future<void> applyRemote(SyncChange change) async {
    if (change.data != null) {
      await _store(change.id, change.version, change.data!);
    }
  }

  @override
  Future<void> onApplied(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) => _store(op.recordId, version, record);

  @override
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) async {
    final local = outboxData(op);
    await _store(op.recordId, version, {...record, ...local});
    return local;
  }

  Future<void> _store(String userId, int version, Map<String, Object?> data) =>
      _db
          .into(_db.profiles)
          .insertOnConflictUpdate(
            ProfilesCompanion.insert(
              userId: userId,
              publicId: data['public_id']! as String,
              nickname: Value(data['nickname'] as String?),
              countryCode: Value(data['country_code'] as String?),
              experience: Value(data['experience'] as String?),
              fishingFrom: Value(data['fishing_from'] as String?),
              fishingMethods: Value(
                jsonEncode(data['fishing_methods'] ?? const <String>[]),
              ),
              version: version,
            ),
          );
}

/// Display units sync; same conflict policy as the profile.
class PreferencesSyncHandler implements SyncEntityHandler {
  const new(this._db);

  final AppDatabase _db;

  @override
  String get entity => 'preferences';

  @override
  Future<void> applyRemote(SyncChange change) async {
    if (change.data != null) {
      await _store(change.id, change.version, change.data!);
    }
  }

  @override
  Future<void> onApplied(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) => _store(op.recordId, version, record);

  @override
  Future<Map<String, Object?>?> onConflict(
    OutboxData op,
    int version,
    Map<String, Object?> record,
  ) async {
    final localUnits = (outboxData(op)['units'] as Map<String, Object?>?) ?? {};
    final serverUnits = record['units']! as Map<String, Object?>;
    await _store(op.recordId, version, {
      'units': {...serverUnits, ...localUnits},
    });
    return {'units': localUnits};
  }

  Future<void> _store(String userId, int version, Map<String, Object?> data) {
    final units = data['units']! as Map<String, Object?>;
    return _db
        .into(_db.preferences)
        .insertOnConflictUpdate(
          PreferencesCompanion.insert(
            userId: userId,
            lengthUnit: units['length']! as String,
            distanceUnit: units['distance']! as String,
            weightUnit: units['weight']! as String,
            temperatureUnit: units['temperature']! as String,
            speedUnit: units['speed']! as String,
            pressureUnit: units['pressure']! as String,
            version: version,
          ),
        );
  }
}
