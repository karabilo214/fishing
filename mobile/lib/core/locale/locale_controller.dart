import 'dart:async';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Interface languages of V1 (spec §30).
const supportedLanguageCodes = ['en', 'de', 'ru', 'uk'];

/// The language chosen in the app, or null for the phone's language.
/// Stored locally (works offline) and sent to the server, which uses it for
/// e-mails.
class LocaleController extends Notifier<Locale?> {
  static const _key = 'app_locale';

  @override
  Locale? build() {
    unawaited(_load());
    return null;
  }

  AppDatabase get _db => ref.read(appDatabaseProvider);

  Future<void> select(Locale? locale) async {
    state = locale;
    if (locale == null) {
      await (_db.delete(_db.syncState)..where((s) => s.key.equals(_key))).go();
      return;
    }
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(key: _key, value: locale.languageCode),
        );
    try {
      await ref
          .read(apiClientProvider)
          .patch('/profile', data: {'locale': locale.languageCode});
    } on AppFailure {
      // Offline or signed out: the app already uses the language; the server
      // copy only affects e-mails.
    }
  }

  Future<void> _load() async {
    final row = await (_db.select(
      _db.syncState,
    )..where((s) => s.key.equals(_key))).getSingleOrNull();
    if (row != null && state == null) {
      state = Locale(row.value);
    }
  }
}

final localeControllerProvider = NotifierProvider<LocaleController, Locale?>(
  LocaleController.new,
);
