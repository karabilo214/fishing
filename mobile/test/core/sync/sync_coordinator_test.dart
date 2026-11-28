import 'package:drift/native.dart';
import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/sync/background_sync.dart';
import 'package:fishtactix/core/sync/sync_providers.dart';
import 'package:fishtactix/features/auth/data/auth_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../network/fake_adapter.dart';

class RecordingBackgroundSync implements BackgroundSync {
  final calls = <String>[];

  @override
  Future<void> initialize() async => calls.add('initialize');

  @override
  Future<void> schedulePeriodic() async => calls.add('periodic');

  @override
  Future<void> requestOnce() async => calls.add('once');

  @override
  Future<void> cancel() async => calls.add('cancel');
}

void main() {
  late AppDatabase db;
  late RecordingBackgroundSync background;
  late ProviderContainer container;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    background = RecordingBackgroundSync();
    final tokens = MemoryTokenStore();
    container = ProviderContainer(
      overrides: [
        appEnvironmentProvider.overrideWithValue(
          const AppEnvironment(
            env: AppEnv.dev,
            apiBaseUrl: 'http://test/api/v1',
          ),
        ),
        appDatabaseProvider.overrideWithValue(db),
        tokenStoreProvider.overrideWithValue(tokens),
        backgroundSyncProvider.overrideWithValue(background),
        apiClientProvider.overrideWith(
          (ref) => buildApiClient(
            environment: ref.watch(appEnvironmentProvider),
            store: tokens,
            onSessionExpired: () async {},
            adapter: FakeAdapter(), // offline
          ),
        ),
      ],
    )..read(syncCoordinatorProvider);
    await pumpEventQueue();
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  AuthResult signInResult() => AuthResult(
    tokens: SessionTokens(
      accessToken: 'a',
      accessTokenExpiresAt: DateTime.now().add(const Duration(minutes: 30)),
      refreshToken: 'r',
      refreshTokenExpiresAt: DateTime.now().add(const Duration(days: 60)),
      deviceId: 'd',
    ),
    account: const Account(
      id: 'u',
      email: 'a@example.com',
      emailVerified: true,
      hasPassword: true,
      locale: 'en',
    ),
  );

  test(
    'schedules background sync after sign-in and cancels it on sign-out',
    () async {
      expect(container.read(sessionControllerProvider), isA<SignedOut>());

      await container
          .read(sessionControllerProvider.notifier)
          .signedIn(signInResult());
      await pumpEventQueue();
      expect(background.calls, contains('periodic'));

      await container.read(sessionControllerProvider.notifier).signOut();
      await pumpEventQueue();
      expect(background.calls.last, 'cancel');
    },
  );

  test('a local change queues a one-off background sync', () {
    container.read(syncCoordinatorProvider).requestSync();

    expect(background.calls, contains('once'));
  });
}
