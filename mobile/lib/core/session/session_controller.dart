import 'dart:async';
import 'dart:convert';

import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/features/auth/data/auth_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Owns the session: restores it at start from local data only (works
/// offline, AC-001), refreshes the account in the background, signs out.
class SessionController extends Notifier<SessionState> {
  static const _accountKey = 'account';
  static const _guestKey = 'guest_mode';

  @override
  SessionState build() {
    ref.listen(sessionExpiredProvider, (_, _) => unawaited(_signOutLocally()));
    unawaited(_restore());
    return const SessionLoading();
  }

  AppDatabase get _db => ref.read(appDatabaseProvider);
  TokenStore get _tokens => ref.read(tokenStoreProvider);
  AuthRepository get _auth => ref.read(authRepositoryProvider);
  List<GuestDataHandler> get _guestData => ref.read(guestDataHandlersProvider);

  /// Starts using the app without an account.
  Future<void> continueAsGuest() async {
    for (final handler in _guestData) {
      await handler.prepare();
    }
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(key: _guestKey, value: '1'),
        );
    state = const Guest();
  }

  /// The answer to "move the data from this phone into the account?".
  /// Without consent the guest data is deleted (clean slate).
  Future<void> resolveGuestData({required bool transfer}) async {
    final current = state;
    if (current is! ConfirmGuestData) {
      return;
    }
    final userId = current.account.id;
    await _db.transaction(() async {
      for (final handler in _guestData) {
        await (transfer ? handler.transferTo(userId) : handler.discard());
      }
    });
    await _leaveGuestMode();
    state = SignedIn(current.account);
  }

  /// Stores the new session after sign-in or registration.
  Future<void> signedIn(AuthResult result) async {
    await _tokens.write(result.tokens);
    await _apply(result.account);
  }

  /// The email has been confirmed.
  Future<void> verified(Account account) => _apply(account);

  /// Signs out: tells the server (best effort) and removes all local data.
  Future<void> signOut() async {
    try {
      await _auth.logout();
    } on AppFailure {
      // Offline or already expired: the local sign-out is what matters.
    }
    await _signOutLocally();
  }

  Future<void> _restore() async {
    final tokens = await _tokens.read();
    if (tokens == null) {
      state = await _isGuest() ? const Guest() : const SignedOut();
      return;
    }

    final cached = await _readCachedAccount();
    if (cached != null) {
      state = await _stateFor(cached);
      unawaited(_refreshAccount());
      return;
    }

    try {
      await _apply(await _auth.fetchAccount());
    } on AppFailure {
      await _signOutLocally();
    }
  }

  Future<void> _refreshAccount() async {
    try {
      await _apply(await _auth.fetchAccount());
    } on AppFailure {
      // Offline: keep the cached account. Expired sessions are handled by
      // sessionExpiredProvider.
    }
  }

  Future<void> _apply(Account account) async {
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: _accountKey,
            value: jsonEncode(account.toJson()),
          ),
        );
    state = await _stateFor(account);
  }

  Future<bool> _isGuest() async =>
      await (_db.select(
        _db.syncState,
      )..where((s) => s.key.equals(_guestKey))).getSingleOrNull() !=
      null;

  Future<bool> _hasGuestData() async {
    for (final handler in _guestData) {
      if (await handler.hasData()) {
        return true;
      }
    }
    return false;
  }

  /// Signed in without guest data worth asking about: leftovers go.
  Future<void> _leaveGuestMode() async {
    for (final handler in _guestData) {
      await handler.discard();
    }
    await (_db.delete(
      _db.syncState,
    )..where((s) => s.key.equals(_guestKey))).go();
  }

  Future<Account?> _readCachedAccount() async {
    final row = await (_db.select(
      _db.syncState,
    )..where((s) => s.key.equals(_accountKey))).getSingleOrNull();
    if (row == null) {
      return null;
    }
    return Account.fromJson(jsonDecode(row.value) as Map<String, Object?>);
  }

  Future<void> _signOutLocally() async {
    await _tokens.clear();
    await _db.clearAll();
    state = const SignedOut();
  }

  Future<SessionState> _stateFor(Account account) async {
    if (!account.emailVerified) {
      return AwaitingVerification(account);
    }
    if (await _hasGuestData()) {
      return ConfirmGuestData(account);
    }
    if (await _isGuest()) {
      await _leaveGuestMode();
    }
    return SignedIn(account);
  }
}

final sessionControllerProvider =
    NotifierProvider<SessionController, SessionState>(SessionController.new);
