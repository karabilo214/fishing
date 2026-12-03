import 'dart:async';
import 'dart:convert';

import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_epoch.dart';
import 'package:fishtactix/core/session/session_media_retention.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/features/auth/data/auth_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_guest_data.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_resolution.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

/// Owns the session: restores it at start from local data only (works
/// offline, AC-001), refreshes the account in the background, signs out.
class SessionController extends Notifier<SessionState> {
  static const _accountKey = 'account';
  static const _guestKey = 'guest_mode';
  Future<void>? _signingOut;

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

  SessionMediaRetention get _media => ref.read(sessionMediaRetentionProvider);
  int get _epoch => ref.read(sessionEpochProvider).value;
  bool _current(int epoch) => ref.mounted && _epoch == epoch;
  int _advance({bool ending = false}) {
    final epoch = ref
        .read(sessionEpochProvider.notifier)
        .advance(endingSession: ending);
    _media.invalidateSession();
    return epoch;
  }

  String? _owner(SessionState value) => switch (value) {
    SignedIn(:final account) ||
    AwaitingVerification(:final account) ||
    ConfirmFishingSession(:final account) => account.id,
    Guest() || ConfirmGuestData() => guestUserId,
    _ => null,
  };

  Future<bool> hasLocalPhotos() async {
    final owner = _owner(state);
    return owner != null && await _media.hasLocalPhotos(owner);
  }

  /// Starts using the app without an account.
  Future<void> continueAsGuest() async {
    final epoch = _advance();
    for (final handler in _guestData) {
      await handler.prepare();
      if (!_current(epoch)) return;
    }
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(key: _guestKey, value: '1'),
        );
    if (_current(epoch)) state = const Guest();
  }

  /// Reads only the pending account's conflict, without moving any records.
  Future<FishingTransferConflict?> guestFishingTransferConflict() async {
    final current = state;
    if (current is! ConfirmGuestData) return null;
    final epoch = _epoch;
    final handlers = _guestData.whereType<FishingSessionsGuestData>();
    if (handlers.isEmpty) return null;
    final conflict = await handlers.first.transferConflict(current.account.id);
    return _current(epoch) && state is ConfirmGuestData ? conflict : null;
  }

  /// The answer to "move the data from this phone into the account?".
  /// Without consent the guest data is deleted (clean slate).
  Future<void> resolveGuestData({
    required bool transfer,
    String? keepActiveFishingSessionId,
  }) async {
    final current = state;
    if (current is! ConfirmGuestData) {
      return;
    }
    final epoch = _epoch;
    final userId = current.account.id;
    try {
      await _db.transaction(() async {
        for (final handler in _guestData) {
          if (!_current(epoch)) throw const _GuestTransferCancelled();
          if (transfer && handler is FishingSessionsGuestData) {
            await handler.transferTo(
              userId,
              keepActiveSessionId: keepActiveFishingSessionId,
            );
          } else {
            await (transfer ? handler.transferTo(userId) : handler.discard());
          }
          if (!_current(epoch)) throw const _GuestTransferCancelled();
        }
        if (transfer) {
          for (final handler in _guestData) {
            if (!_current(epoch)) throw const _GuestTransferCancelled();
            await handler.discard();
            if (!_current(epoch)) throw const _GuestTransferCancelled();
          }
        }
        await (_db.delete(
          _db.syncState,
        )..where((row) => row.key.equals(_guestKey))).go();
        if (!_current(epoch)) throw const _GuestTransferCancelled();
      });
    } on _GuestTransferCancelled {
      return;
    }
    if (_current(epoch)) await _finishFishingAuth(current.account, epoch);
  }

  /// Stores the new session after sign-in or registration.
  Future<void> signedIn(AuthResult result) async {
    final epoch = _advance();
    await _db.transaction(() async {
      if (!_current(epoch)) return;
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: 'session_generation',
              value: const Uuid().v4(),
            ),
          );
      await _tokens.write(result.tokens);
    });
    if (_current(epoch)) await _apply(result.account, epoch);
  }

  /// The email has been confirmed.
  Future<void> verified(Account account) async {
    if (_owner(state) != account.id) return;
    await _apply(account, _epoch);
  }

  /// A caller asks the user before choosing to remove local-only photos.
  Future<void> signOut({bool deleteLocalPhotos = false}) =>
      _signOut(remote: true, deleteLocalPhotos: deleteLocalPhotos);

  Future<void> _signOutLocally() => _signOut(remote: false);

  Future<void> _signOut({
    required bool remote,
    bool deleteLocalPhotos = false,
  }) async {
    if (_signingOut case final Future<void> running) {
      await running;
      return;
    }
    final owner = _owner(state);
    final epoch = _advance(ending: true);
    // Expiry can be signalled inside the credential CAS transaction. The
    // asynchronous cleanup must not inherit that transaction's completed zone.
    final completion = Completer<void>();
    Zone.root.run(() {
      unawaited(
        _performSignOut(
          remote: remote,
          deleteLocalPhotos: deleteLocalPhotos,
          owner: owner,
          epoch: epoch,
        ).then(completion.complete, onError: completion.completeError),
      );
    });
    final task = completion.future;
    _signingOut = task;
    try {
      await task;
    } finally {
      _signingOut = null;
    }
  }

  Future<void> _performSignOut({
    required bool remote,
    required bool deleteLocalPhotos,
    required String? owner,
    required int epoch,
  }) async {
    await _db.transaction(() async {
      if (!_current(epoch)) return;
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(key: 'session_ending', value: 'true'),
          );
    });
    if (!_current(epoch)) return;
    if (owner != null) {
      if (deleteLocalPhotos) {
        try {
          await _media.deleteOwner(owner);
        } on Object {
          await _db.transaction(() async {
            if (_current(epoch)) {
              await (_db.delete(
                _db.syncState,
              )..where((r) => r.key.equals('session_ending'))).go();
            }
          });
          if (_current(epoch)) _advance();
          throw const SessionPhotoDeletionFailure();
        }
      } else {
        try {
          await _media.retainOwner(owner);
        } on Object {
          // Expiry still signs out. Preserve the vault when pausing fails.
        }
      }
    }
    if (!_current(epoch)) return;
    if (remote) {
      try {
        await _auth.logout();
      } on AppFailure {
        // Offline or expired: local sign-out remains authoritative.
      }
    }
    if (!_current(epoch)) return;
    await _db.transaction(() async {
      if (!_current(epoch)) return;
      await _tokens.clear();
      await _db.clearAll();
    });
    if (_current(epoch)) state = const SignedOut();
  }

  Future<void> _restore() async {
    final epoch = _epoch;
    final tokens = await _tokens.read();
    if (!_current(epoch)) return;
    final ending = await (_db.select(
      _db.syncState,
    )..where((r) => r.key.equals('session_ending'))).getSingleOrNull();
    if (!_current(epoch)) return;
    if (ending != null) {
      await _signOutLocally();
      return;
    }
    if (tokens == null) {
      final guest = await _isGuest();
      if (_current(epoch)) state = guest ? const Guest() : const SignedOut();
      return;
    }

    final generation = await (_db.select(
      _db.syncState,
    )..where((r) => r.key.equals('session_generation'))).getSingleOrNull();
    if (!_current(epoch)) return;
    if (generation == null) {
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: 'session_generation',
              value: const Uuid().v4(),
            ),
          );
    }
    final cached = await _readCachedAccount();
    if (!_current(epoch)) return;
    if (cached != null) {
      final next = await _stateFor(cached, epoch);
      if (!_current(epoch)) return;
      state = next;
      unawaited(_refreshAccount());
      return;
    }

    try {
      final account = await _auth.fetchAccount();
      if (_current(epoch)) await _apply(account, epoch);
    } on AppFailure {
      if (_current(epoch)) await _signOutLocally();
    }
  }

  Future<void> _refreshAccount() async {
    final epoch = _epoch;
    try {
      final account = await _auth.fetchAccount();
      if (_current(epoch)) await _apply(account, epoch);
    } on AppFailure {
      // Offline: keep the cached account. Expired sessions are handled by
      // sessionExpiredProvider.
    }
  }

  Future<void> _apply(Account account, int epoch) async {
    if (!_current(epoch)) return;
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: _accountKey,
            value: jsonEncode(account.toJson()),
          ),
        );
    if (!_current(epoch)) return;
    final next = await _stateFor(account, epoch);
    if (!_current(epoch)) return;
    if (next is SignedIn) {
      await _finishFishingAuth(account, epoch);
    } else {
      state = next;
    }
  }

  Future<void> _finishFishingAuth(Account account, int epoch) async {
    if (!_current(epoch)) return;
    if (ref.read(fishingCloudReconciliationEnabledProvider)) {
      final reconcile = FishingSyncResolution(
        _db,
        ref.read(apiClientProvider),
        isCurrent: () => _current(epoch),
      );
      try {
        final conflict = await reconcile.reconcileActive(account.id);
        if (!_current(epoch)) return;
        if (conflict) {
          state = ConfirmFishingSession(account);
          return;
        }
      } on FishingResolutionCancelled {
        return;
      }
    }
    if (_current(epoch)) state = SignedIn(account);
  }

  Future<void> fishingSessionChosen() async {
    final current = state;
    if (current is! ConfirmFishingSession) return;
    final epoch = _epoch;
    await _finishFishingAuth(current.account, epoch);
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
  Future<void> _leaveGuestMode(int epoch) async {
    for (final handler in _guestData) {
      if (!_current(epoch)) return;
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

  Future<SessionState> _stateFor(Account account, int epoch) async {
    if (!account.emailVerified) {
      return AwaitingVerification(account);
    }
    final guestData = await _hasGuestData();
    if (!_current(epoch)) return const SignedOut();
    if (guestData) return ConfirmGuestData(account);
    final guest = await _isGuest();
    if (!_current(epoch)) return const SignedOut();
    if (guest) await _leaveGuestMode(epoch);
    return SignedIn(account);
  }
}

final sessionControllerProvider =
    NotifierProvider<SessionController, SessionState>(SessionController.new);

/// A context switch must roll back every write in the guest merge.
class _GuestTransferCancelled implements Exception {
  const new();
}
