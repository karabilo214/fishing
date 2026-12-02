import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fishtactix/core/auth/serialized_token_store.dart';
import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_epoch.dart';
import 'package:fishtactix/core/session/session_media_retention.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/features/auth/data/auth_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Auth extends Mock implements AuthRepository;

class _Photos extends NoSessionMedia {
  final retained = <String>[];
  final deleted = <String>[];
  bool failDelete = false;
  Completer<void>? retainBarrier;
  final retainEntered = Completer<void>();
  @override
  Future<bool> hasLocalPhotos(String ownerId) async => true;
  @override
  Future<void> retainOwner(String ownerId) async {
    if (!retainEntered.isCompleted) retainEntered.complete();
    await retainBarrier?.future;
    retained.add(ownerId);
  }

  @override
  Future<void> deleteOwner(String ownerId) async {
    if (failDelete) throw StateError('PRIVATE_PATH_CANARY');
    deleted.add(ownerId);
  }
}

Future<void> _settleUntil(bool Function() ready) async {
  for (var i = 0; i < 1000; i++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  fail('Session did not settle.');
}

void main() {
  test(
    'late account refresh cannot reopen retained photos after sign-out',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      const account = Account(
        id: 'owner-a',
        email: 'fixture@example.test',
        emailVerified: true,
        hasPassword: true,
        locale: 'en',
      );
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: 'account',
              value: jsonEncode(account.toJson()),
            ),
          );
      final tokens = MemoryTokenStore()
        ..tokens = SessionTokens(
          accessToken: 'fixture-access',
          accessTokenExpiresAt: DateTime.utc(2099),
          refreshToken: 'fixture-refresh',
          refreshTokenExpiresAt: DateTime.utc(2099),
          deviceId: 'fixture-device',
        );
      final auth = _Auth();
      final started = Completer<void>();
      final response = Completer<Account>();
      when(auth.fetchAccount).thenAnswer((_) {
        started.complete();
        return response.future;
      });
      when(auth.logout).thenAnswer((_) async {});
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          tokenStoreProvider.overrideWithValue(tokens),
          authRepositoryProvider.overrideWithValue(auth),
          guestDataHandlersProvider.overrideWithValue([]),
        ],
      );
      final subscription = container.listen(
        sessionControllerProvider,
        (_, _) {},
      );
      await started.future;
      expect(container.read(sessionControllerProvider), isA<SignedIn>());
      await container.read(sessionControllerProvider.notifier).signOut();
      response.complete(account);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(container.read(sessionControllerProvider), isA<SignedOut>());
      expect(tokens.tokens, isNull);
      expect(
        await (db.select(
          db.syncState,
        )..where((row) => row.key.equals('account'))).getSingleOrNull(),
        isNull,
      );
      subscription.close();
      container.dispose();
      await db.close();
    },
  );
  for (final action in [
    'keep',
    'delete',
    'expire',
    'expire-cas',
    'delete-failure',
  ]) {
    test(
      'photo retention follows explicit $action without erasing on expiry',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        const account = Account(
          id: 'owner-a',
          email: 'fixture@example.test',
          emailVerified: true,
          hasPassword: true,
          locale: 'en',
        );
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'account',
                value: jsonEncode(account.toJson()),
              ),
            );
        final tokens = MemoryTokenStore()
          ..tokens = SessionTokens(
            accessToken: 'fixture-access',
            accessTokenExpiresAt: DateTime.utc(2099),
            refreshToken: 'fixture-refresh',
            refreshTokenExpiresAt: DateTime.utc(2099),
            deviceId: 'fixture-device',
          );
        final auth = _Auth();
        when(auth.fetchAccount).thenAnswer((_) async => account);
        when(auth.logout).thenAnswer((_) async {});
        final photos = _Photos()..failDelete = action == 'delete-failure';
        if (action == 'expire-cas') photos.retainBarrier = Completer<void>();
        final serialized = SerializedTokenStore(db, tokens);
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            tokenStoreProvider.overrideWithValue(
              action == 'expire-cas' ? serialized : tokens,
            ),
            authRepositoryProvider.overrideWithValue(auth),
            guestDataHandlersProvider.overrideWithValue([]),
            sessionMediaRetentionProvider.overrideWithValue(photos),
          ],
        );
        final subscription = container.listen(
          sessionControllerProvider,
          (_, _) {},
        );
        addTearDown(() async {
          subscription.close();
          container.dispose();
          await db.close();
        });
        await _settleUntil(
          () => container.read(sessionControllerProvider) is SignedIn,
        );
        final controller = container.read(sessionControllerProvider.notifier);
        if (action == 'delete-failure') {
          await expectLater(
            controller.signOut(deleteLocalPhotos: true),
            throwsA(isA<SessionPhotoDeletionFailure>()),
          );
          expect(container.read(sessionControllerProvider), isA<SignedIn>());
          expect(tokens.tokens, isNotNull);
          expect(container.read(sessionEpochProvider).ending, isFalse);
          verifyNever(auth.logout);
        } else {
          if (action.startsWith('expire')) {
            if (action == 'expire-cas') {
              final expected = tokens.tokens!;
              expect(
                await serialized.replaceIfCurrent(
                  expected,
                  null,
                  onCommitted: () async {
                    container.read(sessionExpiredProvider.notifier).fire();
                  },
                ),
                isTrue,
              );
              await photos.retainEntered.future;
              photos.retainBarrier!.complete();
            } else {
              container.read(sessionExpiredProvider.notifier).fire();
            }
            await _settleUntil(
              () => container.read(sessionControllerProvider) is SignedOut,
            );
            verifyNever(auth.logout);
          } else {
            await controller.signOut(deleteLocalPhotos: action == 'delete');
            verify(auth.logout).called(1);
          }
          expect(container.read(sessionControllerProvider), isA<SignedOut>());
          expect(tokens.tokens, isNull);
          expect(photos.deleted, action == 'delete' ? ['owner-a'] : isEmpty);
          expect(photos.retained, action == 'delete' ? isEmpty : ['owner-a']);
          await controller.verified(account);
          expect(container.read(sessionControllerProvider), isA<SignedOut>());
        }
      },
    );
  }
}
