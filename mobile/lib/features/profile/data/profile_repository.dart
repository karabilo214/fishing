import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/core/sync/sync_queue.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Profile and display units as the UI sees them (local copy).
class ProfileView {
  const new({required this.profile, required this.preferences});

  final Profile profile;
  final Preference? preferences;

  List<String> get fishingMethods =>
      (jsonDecode(profile.fishingMethods) as List<Object?>).cast<String>();
}

/// Reads from and writes to the local database; changes are queued for sync
/// so editing works offline (§24).
class ProfileRepository {
  const new(this._db, this._queue, this._onChanged);

  final AppDatabase _db;
  final SyncQueue _queue;
  final void Function() _onChanged;

  Stream<ProfileView?> watch(String userId) {
    final query = _db.select(_db.profiles).join([
      leftOuterJoin(
        _db.preferences,
        _db.preferences.userId.equalsExp(_db.profiles.userId),
      ),
    ])..where(_db.profiles.userId.equals(userId));

    return query.watchSingleOrNull().map(
      (row) => row == null
          ? null
          : ProfileView(
              profile: row.readTable(_db.profiles),
              preferences: row.readTableOrNull(_db.preferences),
            ),
    );
  }

  /// Units only (a guest has no profile).
  Stream<Preference?> watchPreferences(String userId) => (_db.select(
    _db.preferences,
  )..where((p) => p.userId.equals(userId))).watchSingleOrNull();

  /// Fields use the API names: nickname, experience, fishing_from,
  /// fishing_methods.
  Future<void> updateProfile(
    String userId,
    Map<String, Object?> changes,
  ) async {
    await _db.transaction(() async {
      final current = await (_db.select(
        _db.profiles,
      )..where((p) => p.userId.equals(userId))).getSingle();

      await (_db.update(
        _db.profiles,
      )..where((p) => p.userId.equals(userId))).write(
        ProfilesCompanion(
          nickname: changes.containsKey('nickname')
              ? Value(changes['nickname'] as String?)
              : const Value.absent(),
          experience: changes.containsKey('experience')
              ? Value(changes['experience'] as String?)
              : const Value.absent(),
          fishingFrom: changes.containsKey('fishing_from')
              ? Value(changes['fishing_from'] as String?)
              : const Value.absent(),
          fishingMethods: changes.containsKey('fishing_methods')
              ? Value(jsonEncode(changes['fishing_methods']))
              : const Value.absent(),
        ),
      );

      await _queue.enqueueUpsert(
        entity: 'profile',
        recordId: userId,
        baseVersion: current.version,
        data: changes,
      );
    });
    _onChanged();
  }

  /// Units use the API keys: length, distance, weight, temperature, speed,
  /// pressure.
  Future<void> updateUnit(String userId, String key, String value) async {
    await _db.transaction(() async {
      final current = await (_db.select(
        _db.preferences,
      )..where((p) => p.userId.equals(userId))).getSingle();

      final companion = switch (key) {
        'length' => PreferencesCompanion(lengthUnit: Value(value)),
        'distance' => PreferencesCompanion(distanceUnit: Value(value)),
        'weight' => PreferencesCompanion(weightUnit: Value(value)),
        'temperature' => PreferencesCompanion(temperatureUnit: Value(value)),
        'speed' => PreferencesCompanion(speedUnit: Value(value)),
        'pressure' => PreferencesCompanion(pressureUnit: Value(value)),
        _ => throw ArgumentError.value(key, 'key'),
      };
      await (_db.update(
        _db.preferences,
      )..where((p) => p.userId.equals(userId))).write(companion);

      // A guest's data stays on the phone (moved on sign-in with consent).
      if (userId == guestUserId) {
        return;
      }
      await _queue.enqueueUpsert(
        entity: 'preferences',
        recordId: userId,
        baseVersion: current.version,
        data: {
          'units': {key: value},
        },
      );
    });
    if (userId != guestUserId) {
      _onChanged();
    }
  }
}

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(syncQueueProvider),
    () => ref.read(syncCoordinatorProvider).requestSync(),
  ),
);
