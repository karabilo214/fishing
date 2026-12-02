import 'dart:convert';

import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/db/app_database.dart';

/// A worker cannot adopt a later login, including re-entry as the same owner.
class BackgroundSession {
  const new(this.db, this.owner, this.generation);
  final AppDatabase db;
  final String owner;
  final String generation;
  Future<bool> isCurrent() async {
    final rows =
        await (db.select(db.syncState)..where(
              (r) => r.key.isIn([
                'account',
                'session_generation',
                'session_ending',
              ]),
            ))
            .get();
    final values = {for (final row in rows) row.key: row.value};
    if (values.containsKey('session_ending') ||
        values['session_generation'] != generation) {
      return false;
    }
    final account = jsonDecode(values['account'] ?? 'null');
    return account is Map<String, Object?> && account['id'] == owner;
  }

  /// Expiry never deletes the vault, even when pausing its jobs fails.
  Future<void> endKeepingPhotos(Future<void> Function() retain) =>
      db.transaction(() async {
        if (!await isCurrent()) return;
        try {
          await retain();
        } on Object {
          /* Preserve files; the session still ends. */
        }
        await db.clearAll();
      });
}

/// Rotation stays in the captured session; a stale worker cannot clear or
/// overwrite credentials installed by another login.
class BackgroundTokenStore implements TokenStore, ConditionalTokenStore {
  const new(this.store, this.session);
  final TokenStore store;
  final BackgroundSession session;
  @override
  Future<SessionTokens?> read() => session.db.transaction(
    () async => await session.isCurrent() ? await store.read() : null,
  );
  @override
  Future<void> write(SessionTokens tokens) async {
    await session.db.transaction(() async {
      if (await session.isCurrent()) await store.write(tokens);
    });
  }

  @override
  Future<void> clear() async {
    await session.db.transaction(() async {
      if (await session.isCurrent()) await store.clear();
    });
  }

  @override
  Future<bool> replaceIfCurrent(
    SessionTokens expected,
    SessionTokens? next, {
    Future<void> Function()? onCommitted,
  }) => session.db.transaction(() async {
    if (!await session.isCurrent() ||
        (await store.read())?.refreshToken != expected.refreshToken) {
      return false;
    }
    if (next == null) {
      await store.clear();
    } else {
      await store.write(next);
    }
    await onCommitted?.call();
    return true;
  });
}
