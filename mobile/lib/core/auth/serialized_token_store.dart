import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/db/app_database.dart';

/// Serializes credential commits with login/logout across database isolates.
class SerializedTokenStore implements TokenStore, ConditionalTokenStore {
  const new(this.db, this.store);
  final AppDatabase db;
  final TokenStore store;
  @override
  Future<SessionTokens?> read() => store.read();
  @override
  Future<void> write(SessionTokens tokens) =>
      db.transaction(() => store.write(tokens));
  @override
  Future<void> clear() => db.transaction(store.clear);
  @override
  Future<bool> replaceIfCurrent(
    SessionTokens expected,
    SessionTokens? next, {
    Future<void> Function()? onCommitted,
  }) => db.transaction(() async {
    if ((await store.read())?.refreshToken != expected.refreshToken) {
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
