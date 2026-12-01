import 'dart:async';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Light, dark or the phone's setting (the default). A device preference:
/// stored locally and not synced, like the screen brightness.
class ThemeModeController extends Notifier<ThemeMode> {
  static const _key = 'app_theme_mode';

  @override
  ThemeMode build() {
    unawaited(_load());
    return ThemeMode.system;
  }

  AppDatabase get _db => ref.read(appDatabaseProvider);

  Future<void> select(ThemeMode mode) async {
    state = mode;
    if (mode == ThemeMode.system) {
      await (_db.delete(_db.syncState)..where((s) => s.key.equals(_key))).go();
      return;
    }
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(key: _key, value: mode.name),
        );
  }

  Future<void> _load() async {
    final row = await (_db.select(
      _db.syncState,
    )..where((s) => s.key.equals(_key))).getSingleOrNull();
    if (row == null || state != ThemeMode.system) {
      return;
    }
    state = ThemeMode.values.firstWhere(
      (m) => m.name == row.value,
      orElse: () => ThemeMode.system,
    );
  }
}

final themeModeControllerProvider =
    NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);
