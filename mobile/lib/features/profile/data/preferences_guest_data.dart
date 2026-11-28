import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';

/// Display units of a guest. Defaults match the server (metric for everyone).
class PreferencesGuestData implements GuestDataHandler {
  const new(this._db);

  static const defaults = <String, String>{
    'length': 'm',
    'distance': 'km',
    'weight': 'kg',
    'temperature': 'c',
    'speed': 'm_s',
    'pressure': 'hpa',
  };

  final AppDatabase _db;

  /// Creates the guest's units with the defaults if they do not exist yet.
  @override
  Future<void> prepare() => _db
      .into(_db.preferences)
      .insert(
        PreferencesCompanion.insert(
          userId: guestUserId,
          lengthUnit: defaults['length']!,
          distanceUnit: defaults['distance']!,
          weightUnit: defaults['weight']!,
          temperatureUnit: defaults['temperature']!,
          speedUnit: defaults['speed']!,
          pressureUnit: defaults['pressure']!,
          version: 0,
        ),
        mode: InsertMode.insertOrIgnore,
      );

  @override
  Future<bool> hasData() async => (await _changedUnits()).isNotEmpty;

  /// Only the units the guest changed are sent: an existing account keeps its
  /// other settings. The operation has no base version, so the server answers
  /// with a conflict and the engine rebases the change onto the account's
  /// current version (PreferencesSyncHandler.onConflict).
  @override
  Future<void> transferTo(String userId) => _db.transaction(() async {
    final changed = await _changedUnits();
    if (changed.isNotEmpty) {
      await SyncQueue(_db).enqueueUpsert(
        entity: 'preferences',
        recordId: userId,
        baseVersion: null,
        data: {'units': changed},
      );
    }
    await discard();
  });

  @override
  Future<void> discard() => (_db.delete(
    _db.preferences,
  )..where((p) => p.userId.equals(guestUserId))).go();

  Future<Map<String, String>> _changedUnits() async {
    final row = await (_db.select(
      _db.preferences,
    )..where((p) => p.userId.equals(guestUserId))).getSingleOrNull();
    if (row == null) {
      return const {};
    }
    final current = {
      'length': row.lengthUnit,
      'distance': row.distanceUnit,
      'weight': row.weightUnit,
      'temperature': row.temperatureUnit,
      'speed': row.speedUnit,
      'pressure': row.pressureUnit,
    };
    return {
      for (final MapEntry(:key, :value) in current.entries)
        if (defaults[key] != value) key: value,
    };
  }
}
