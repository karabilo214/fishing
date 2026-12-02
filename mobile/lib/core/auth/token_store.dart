import 'dart:convert';

import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persistent storage of the session tokens.
abstract interface class TokenStore {
  Future<SessionTokens?> read();

  Future<void> write(SessionTokens tokens);

  Future<void> clear();
}

/// Commits a refresh result only while the request's session is still current.
abstract interface class ConditionalTokenStore {
  Future<bool> replaceIfCurrent(
    SessionTokens expected,
    SessionTokens? next, {
    Future<void> Function()? onCommitted,
  });
}

/// Tokens encrypted with a key held in the Android Keystore.
class SecureTokenStore implements TokenStore {
  const new([this._storage = const FlutterSecureStorage()]);

  static const _key = 'session_tokens';

  final FlutterSecureStorage _storage;

  @override
  Future<SessionTokens?> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) {
      return null;
    }

    try {
      return SessionTokens.fromJson(jsonDecode(raw) as Map<String, Object?>);
    } on Object {
      // Corrupted or from an incompatible version: treat as signed out.
      await clear();
      return null;
    }
  }

  @override
  Future<void> write(SessionTokens tokens) =>
      _storage.write(key: _key, value: jsonEncode(tokens.toJson()));

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// In-memory store for tests.
class MemoryTokenStore implements TokenStore {
  SessionTokens? tokens;

  @override
  Future<SessionTokens?> read() async => tokens;

  @override
  Future<void> write(SessionTokens tokens) async => this.tokens = tokens;

  @override
  Future<void> clear() async => tokens = null;
}
