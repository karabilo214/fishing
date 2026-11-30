import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fishtactix/app/app.dart';
import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:fishtactix/core/sync/background_sync.dart';
import 'package:fishtactix/features/profile/data/preferences_guest_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../core/network/fake_adapter.dart';

const _account = Account(
  id: '11111111-1111-1111-1111-111111111111',
  email: 'angler@example.com',
  emailVerified: true,
  hasPassword: true,
  locale: 'en',
);

void main() {
  late AppDatabase db;
  late MemoryTokenStore tokens;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    tokens = MemoryTokenStore();
  });

  tearDown(() => db.close());

  Future<void> signIn({required bool verified}) async {
    tokens.tokens = SessionTokens(
      accessToken: 'access',
      accessTokenExpiresAt: DateTime.now().add(const Duration(minutes: 30)),
      refreshToken: 'refresh',
      refreshTokenExpiresAt: DateTime.now().add(const Duration(days: 60)),
      deviceId: 'device-1',
    );
    await db
        .into(db.syncState)
        .insert(
          SyncStateCompanion.insert(
            key: 'account',
            value: jsonEncode(
              _account.copyWith(emailVerified: verified).toJson(),
            ),
          ),
        );
  }

  Widget app() => ProviderScope(
    overrides: [
      appEnvironmentProvider.overrideWithValue(
        const AppEnvironment(env: AppEnv.dev, apiBaseUrl: 'http://test/api/v1'),
      ),
      appDatabaseProvider.overrideWithValue(db),
      tokenStoreProvider.overrideWithValue(tokens),
      backgroundSyncProvider.overrideWithValue(_NoBackgroundSync()),
      // Offline: every request fails with a connection error (AC-001).
      apiClientProvider.overrideWith(
        (ref) => buildApiClient(
          environment: ref.watch(appEnvironmentProvider),
          store: tokens,
          onSessionExpired: () async {},
          adapter: FakeAdapter(),
        ),
      ),
    ],
    child: const FishTactixApp(),
  );

  testWidgets('a new user sees the welcome screen', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Your smart fishing assistant'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('a new user starts without an account in one tap', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Start without an account'));
    await tester.tap(find.text('Start without an account'));
    await tester.pumpAndSettle();

    expect(
      find.text('Your fishing assistant is getting ready.'),
      findsOneWidget,
    );

    // The guest stays a guest after a restart.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(
      find.text('Your fishing assistant is getting ready.'),
      findsOneWidget,
    );
  });

  testWidgets('a guest moves between the main sections', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start without an account'));
    await tester.tap(find.text('Start without an account'));
    await tester.pumpAndSettle();

    final bar = find.byType(NavigationBar);
    for (final label in ['Home', 'Map', 'Fishing', 'Tackle box', 'More']) {
      expect(
        find.descendant(of: bar, matching: find.text(label)),
        findsOneWidget,
      );
    }

    await tester.tap(find.descendant(of: bar, matching: find.text('Map')));
    await tester.pumpAndSettle();
    expect(
      find.text('This section is coming in a future update.'),
      findsOneWidget,
    );

    await tester.tap(find.descendant(of: bar, matching: find.text('More')));
    await tester.pumpAndSettle();
    expect(find.text('Hall of Fame'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);

    // Back returns to "More" with the bar.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Hall of Fame'), findsOneWidget);

    await tester.tap(find.descendant(of: bar, matching: find.text('Home')));
    await tester.pumpAndSettle();
    expect(
      find.text('Your fishing assistant is getting ready.'),
      findsOneWidget,
    );
  });

  testWidgets('signing in with guest data asks whether to move it', (
    tester,
  ) async {
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    await PreferencesGuestData(db).prepare();
    await db
        .update(db.preferences)
        .write(const PreferencesCompanion(temperatureUnit: Value('f')));
    await signIn(verified: true);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Move data from this phone?'), findsOneWidget);

    await tester.tap(find.text('Move to my account'));
    await tester.pumpAndSettle();

    expect(
      find.text('Your fishing assistant is getting ready.'),
      findsOneWidget,
    );
    final ops = await db.select(db.outbox).get();
    expect(ops.single.entity, 'preferences');
    expect(ops.single.recordId, _account.id);
    expect(jsonDecode(ops.single.data), {
      'units': {'temperature': 'f'},
    });
  });

  testWidgets('a form error disappears as soon as the field is fixed', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sign up with email'));
    await tester.tap(find.text('Sign up with email'));
    await tester.pumpAndSettle();

    // Typing before the first submit shows no errors.
    final email = find.byType(TextFormField).first;
    await tester.enterText(email, 'angler');
    await tester.pump();
    expect(find.text('Enter a valid email'), findsNothing);

    await tester.ensureVisible(find.text('Create account'));
    await tester.tap(find.text('Create account'));
    await tester.pump();
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('At least 8 characters'), findsOneWidget);

    await tester.enterText(email, 'angler@example.com');
    await tester.pump();
    expect(find.text('Enter a valid email'), findsNothing);
    expect(find.text('At least 8 characters'), findsOneWidget);
  });

  testWidgets('the welcome screen is translated into Russian', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ru')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Ваш умный помощник на рыбалке'), findsOneWidget);
  });

  testWidgets('a signed-in user opens the home screen without a network', (
    tester,
  ) async {
    await signIn(verified: true);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(
      find.text('Your fishing assistant is getting ready.'),
      findsOneWidget,
    );
  });

  testWidgets('an unverified account is asked for the email code', (
    tester,
  ) async {
    await signIn(verified: false);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Confirm your email'), findsOneWidget);
    expect(
      find.text('We sent a 6-digit code to angler@example.com'),
      findsOneWidget,
    );
  });
}

class _NoBackgroundSync implements BackgroundSync {
  @override
  Future<void> initialize() async {}

  @override
  Future<void> schedulePeriodic() async {}

  @override
  Future<void> requestOnce() async {}

  @override
  Future<void> cancel() async {}
}
