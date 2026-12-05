import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fishtactix/app/app.dart';
import 'package:fishtactix/app/splash_screen.dart';
import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/public_http_client.dart';
import 'package:fishtactix/core/session/account.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_epoch.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/core/sync/background_sync.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_activity_provider.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/profile/data/preferences_guest_data.dart';
import 'package:fishtactix/features/recommendations/data/device_timezone.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_clock.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../core/network/fake_adapter.dart';
import '../features/recommendations/ranking_fixtures.dart';
import '../features/weather/weather_fixtures.dart';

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
  late FakeLocation location;
  late FakeAdapter adapter;

  setUp(() {
    location = FakeLocation();
    adapter = FakeAdapter();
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

  Widget app({Map<String, double?>? activity, DateTime Function()? clock}) =>
      ProviderScope(
        overrides: [
          if (clock != null) ...[
            recommendationClockProvider.overrideWithValue(clock),
            deviceTimezoneProvider.overrideWithValue(const _UtcTimezone()),
          ],
          if (activity != null)
            waterbodyActivityProvider.overrideWith(
              (ref, location) => WaterbodyActivity(
                species: 'Esox lucius',
                index: activity[location.id],
                regional: false,
              ),
            ),
          appEnvironmentProvider.overrideWithValue(
            const AppEnvironment(
              env: AppEnv.dev,
              apiBaseUrl: 'http://test/api/v1',
            ),
          ),
          appDatabaseProvider.overrideWithValue(db),
          mediaOwnerContextProvider.overrideWith(
            (ref) => MediaOwnerContext(
              ownerId: switch (ref.watch(sessionControllerProvider)) {
                Guest() => guestUserId,
                SignedIn(:final account) => account.id,
                _ => null,
              },
              sessionEpoch: ref.watch(sessionEpochProvider).value,
              cloudAllowed: false,
            ),
          ),
          tokenStoreProvider.overrideWithValue(tokens),
          backgroundSyncProvider.overrideWithValue(_NoBackgroundSync()),
          locationServiceProvider.overrideWithValue(location),
          // Offline: every request fails with a connection error (AC-001).
          apiClientProvider.overrideWith(
            (ref) => buildApiClient(
              environment: ref.watch(appEnvironmentProvider),
              store: tokens,
              onSessionExpired: () async {},
              adapter: adapter,
            ),
          ),
          publicHttpClientProvider.overrideWith((ref) {
            final client = PublicHttpClient(
              ref.watch(appEnvironmentProvider),
              adapter: adapter,
            );
            ref.onDispose(client.close);
            return client;
          }),
        ],
        child: const FishTactixApp(),
      );

  appTest('a new user sees the welcome screen', (tester) async {
    await tester.pumpWidget(app());
    await waitForStartupImage(tester);
    await tester.pumpAndSettle();

    expect(find.text('Your smart fishing assistant'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  appTest('a new user starts without an account in one tap', (tester) async {
    await tester.pumpWidget(app());
    await waitForStartupImage(tester);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Start without an account'));
    await tester.tap(find.text('Start without an account'));
    await tester.pumpAndSettle();

    expect(find.text('Weather for your place'), findsOneWidget);

    // The guest stays a guest after a restart.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Weather for your place'), findsOneWidget);
  });

  appTest('a guest moves between the main sections', (tester) async {
    await tester.pumpWidget(app());
    await waitForStartupImage(tester);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start without an account'));
    await tester.tap(find.text('Start without an account'));
    await tester.pumpAndSettle();

    final bar = find.byType(NavigationBar);
    for (final label in ['Home', 'Bites', 'Fishing', 'Tackle box', 'More']) {
      expect(
        find.descendant(of: bar, matching: find.text(label)),
        findsOneWidget,
      );
    }

    // The fishing section opens its offline start form without an account.
    await tester.tap(find.descendant(of: bar, matching: find.text('Fishing')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fishing-place-camera')), findsOneWidget);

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
    expect(find.text('Weather for your place'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Weather'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Weather'), findsOneWidget, reason: 'the weather strip');
  });

  appTest('guest records offline event marks and reopens the same session', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await waitForStartupImage(tester);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start without an account'));
    await tester.tap(find.text('Start without an account'));
    await tester.pumpAndSettle();
    final bar = find.byType(NavigationBar);
    await tester.tap(find.descendant(of: bar, matching: find.text('Fishing')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fishing-place-camera')), findsOneWidget);
    expect(find.byKey(const ValueKey('fishing-place')), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('fishing-place-more')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fishing-place-more')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('fishing-place')),
      'Offline event fixture',
    );
    Future<void> action(String key) async {
      final finder = find.byKey(ValueKey(key));
      if (finder.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          finder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await action('fishing-start');
    final initial = (jsonDecode(
      (await db.select(db.fishingSessions).get()).single.payload,
    ) as Map)['initial_snapshot'];
    await action('fishing-event-bite');
    await action('fishing-event-bait');
    await action('fishing-event-catch');
    expect(find.byKey(const ValueKey('catch-offer-camera')), findsOneWidget);
    expect(await db.select(db.fishingEvents).get(), hasLength(3));
    await action('catch-offer-skip');
    await action('fishing-event-move');
    final rows = await db.select(db.fishingEvents).get();
    expect(rows, hasLength(4));
    expect(rows.every((row) => row.ownerId == guestUserId), isTrue);
    expect(rows.map((row) => row.type).toSet(), {
      'bite',
      'catch',
      'bait_change',
      'point_change',
    });
    final session = (await db.select(db.fishingSessions).get()).single;
    expect((jsonDecode(session.payload) as Map)['initial_snapshot'], initial);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: bar, matching: find.text('More')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: bar, matching: find.text('Fishing')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('fishing-place-more')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fishing-place-more')));
    await tester.pumpAndSettle();
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
    for (
      var attempt = 0;
      attempt < 100 &&
          find.byKey(const ValueKey('fishing-event-bite')).evaluate().isEmpty;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.scrollUntilVisible(
      find.text('Offline event fixture'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('fishing-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Offline event fixture'), findsWidgets);
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Bite marks: 2'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('fishing-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Bite marks: 2'), findsOneWidget);
    expect(find.text('Catch marks: 1'), findsOneWidget);
    expect((await db.select(db.fishingSessions).get()).single.id, session.id);
    expect(location.requests, 0);
    expect(
      adapter.requests.where(
        (request) =>
            request.method == 'POST' &&
            request.path.contains('recommendations'),
      ),
      isEmpty,
    );
  });

  appTest('home offers waterbodies and opens the full weather from a strip', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    location
      ..state = LocationAccess.denied
      ..afterRequest = LocationAccess.granted
      ..point = GridPoint.rounded(61.0012, 24.0049);
    adapter
      ..on(
        'GET',
        '/weather/forecast',
        (_) => json(200, {'data': forecastData()}),
      )
      ..on('GET', '/waterbodies/nearby', (_) => json(200, nearbyData()))
      ..on('GET', nearImageUrl, pictureResponse)
      ..on(
        'GET',
        '/weather/alerts',
        (_) => json(
          200,
          alertsData(alerts: [alertData(expires: '2099-01-01T00:00:00Z')]),
        ),
      )
      ..on(
        'GET',
        '/astronomy',
        (o) => json(200, {
          'data': astronomyData(o.queryParameters['date']! as String),
        }),
      );
    await tester.pumpWidget(app());
    await waitForStartupImage(tester);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start without an account'));
    await tester.tap(find.text('Start without an account'));
    await tester.pumpAndSettle();

    // Location is asked for only on an explicit tap.
    expect(location.requests, 0);
    await tester.tap(find.text('Allow location'));
    await tester.pumpAndSettle();

    expect(location.requests, 1);
    expect(adapter.requests.first.queryParameters, {'lat': 61.0, 'lon': 24.0});
    final nearby = adapter.requests.firstWhere(
      (r) => r.path == '/waterbodies/nearby',
    );
    expect(nearby.queryParameters['lat'], 61.0);

    // The closest lake leads the list while activity is unknown.
    expect(find.textContaining('© OpenStreetMap'), findsNothing);
    expect(find.text('Where to fish'), findsOneWidget);
    expect(find.text('We suggest'), findsNothing);
    expect(find.text('Pyhäjärvi'), findsOneWidget);
    expect(find.text('—'), findsWidgets);
    // The picture from an open source carries its credit.
    expect(
      find.text('Photo: A. Kuvaaja, CC BY-SA 3.0, via Wikimedia Commons'),
      findsOneWidget,
    );
    expect(find.byType(Image), findsWidgets);

    // A card without a photo uses readable surface text in the light theme.
    await tester.scrollUntilVisible(
      find.text('Kyyvesi'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final plainCard = find
        .ancestor(of: find.text('Kyyvesi'), matching: find.byType(Card))
        .first;
    expect(
      tester
          .widgetList<ColoredBox>(
            find.ancestor(
              of: find.text('Kyyvesi'),
              matching: find.byType(ColoredBox),
            ),
          )
          .every((box) => box.color.a == 0),
      isTrue,
    );
    final outline = tester
        .widget<RichText>(
          find.descendant(
            of: find.text('Kyyvesi'),
            matching: find.byType(RichText),
          ),
        )
        .text
        .style
        ?.shadows;
    expect(outline, isNotEmpty);
    expect(outline!.every((shadow) => shadow.blurRadius == 0), isTrue);
    final plainTheme = Theme.of(tester.element(find.text('Kyyvesi')));
    expect(plainTheme.brightness, Brightness.light);
    final plainFacts = find.descendant(
      of: plainCard,
      matching: find.textContaining('Lake ·'),
    );
    expect(plainFacts, findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Kyyvesi')).style?.color,
      plainTheme.colorScheme.onSurface,
    );
    expect(
      tester.widget<Text>(plainFacts).style?.color,
      plainTheme.colorScheme.onSurface,
    );
    expect(
      tester
          .widget<HomeActivityIndex>(
            find.descendant(
              of: plainCard,
              matching: find.byType(HomeActivityIndex),
            ),
          )
          .color,
      plainTheme.colorScheme.onSurface,
    );

    // The full photo credit remains available, while its small single line
    // sits below the activity index rather than covering the image header.
    final credit = find.text(
      'Photo: A. Kuvaaja, CC BY-SA 3.0, via Wikimedia Commons',
    );
    await tester.scrollUntilVisible(
      credit,
      -150,
      scrollable: find.byType(Scrollable).first,
    );
    final creditTheme = Theme.of(tester.element(credit));
    final creditText = tester.widget<Text>(credit);
    expect(creditText.maxLines, 1);
    expect(
      creditText.style?.fontSize,
      creditTheme.textTheme.labelSmall!.fontSize! / 2,
    );
    final photoTitle = tester.widget<RichText>(
      find.descendant(
        of: find.text('Pyhäjärvi'),
        matching: find.byType(RichText),
      ),
    );
    expect(photoTitle.text.style?.shadows, isNotEmpty);
    expect(
      photoTitle.text.style!.shadows!.every((shadow) => shadow.blurRadius == 0),
      isTrue,
    );
    final photoCard = find.byKey(const ValueKey('offered-w-near'));
    final photoIndex = find.descendant(
      of: photoCard,
      matching: find.byType(HomeActivityIndex),
    );
    expect(
      tester.getTopLeft(credit).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(photoIndex).dy),
    );
    expect(find.text('Sleet'), findsNothing);
    final strip = find.textContaining('1.5\u00a0°C');
    await tester.scrollUntilVisible(
      strip,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(strip, findsOneWidget);
    expect(find.textContaining('1,023.1\u00a0hPa'), findsOneWidget);
    // A warning is in effect: badge with "!".
    expect(find.byIcon(Icons.priority_high), findsOneWidget);

    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(strip), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(strip);
    await tester.pumpAndSettle();
    expect(find.text('Weather'), findsOneWidget);
    // The official warning, as issued, with its level in words.
    expect(find.text('Orange wind warning'), findsOneWidget);
    expect(find.textContaining('Orange level'), findsOneWidget);
    await tester.tap(find.text('Orange wind warning'));
    await tester.pumpAndSettle();
    expect(find.text('Stay off the lakes.'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Sleet'), 200);
    expect(find.text('1.5\u00a0°C'), findsOneWidget);
    expect(find.text('SW'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Wind')).dy,
      tester.getTopLeft(find.text('Humidity')).dy,
    );
    expect(
      tester.getTopLeft(find.text('Humidity')).dx,
      greaterThan(tester.getTopLeft(find.text('Wind')).dx),
    );
    await tester.scrollUntilVisible(find.text('1,023.1\u00a0hPa'), 200);
    expect(find.textContaining('Falling over 3 h'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Waning gibbous'), 200);
    expect(find.text('Waning gibbous'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Sunrise')).dy,
      tester.getTopLeft(find.text('Sunset')).dy,
    );
    expect(
      tester.getTopLeft(find.text('Sunset')).dx,
      greaterThan(tester.getTopLeft(find.text('Sunrise')).dx),
    );
    await tester.scrollUntilVisible(
      find.text('Weather data from MET Norway'),
      200,
    );
    expect(find.textContaining('Updated'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Weather data from MET Norway')).dy,
      greaterThan(tester.getTopLeft(find.text('Sunset')).dy),
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ListView).first, const Offset(0, 900), 2000);
    await tester.pumpAndSettle();
    expect(find.text('Where to fish'), findsOneWidget);

    // Offline after a restart: the saved copy is shown.
    adapter.routes.clear();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Pyhäjärvi'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('1.5\u00a0°C'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.scrollUntilVisible(
      find.textContaining('1.5\u00a0°C'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('1.5\u00a0°C'), findsOneWidget);
  });

  appTest('best activity is a fixed hero with smaller alternatives below', (
    tester,
  ) async {
    location
      ..state = LocationAccess.granted
      ..point = const GridPoint(61, 24);
    adapter
      ..on(
        'GET',
        '/weather/forecast',
        (_) => json(200, {'data': forecastData()}),
      )
      ..on('GET', '/waterbodies/nearby', (_) => json(200, nearbyData()))
      ..on('GET', nearImageUrl, pictureResponse)
      ..on('GET', '/weather/alerts', (_) => json(200, alertsData()))
      ..on(
        'GET',
        '/astronomy',
        (_) => json(200, {'data': astronomyData('2026-12-01')}),
      );
    await tester.pumpWidget(app(activity: {'w-near': 35, 'w-far': 85}));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start without an account'));
    await tester.tap(find.text('Start without an account'));
    await tester.pumpAndSettle();
    final hero = find.byKey(const ValueKey('offered-w-far'));
    expect(hero, findsOneWidget);
    expect(
      find.descendant(of: hero, matching: find.text('85')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(PageView), matching: hero),
      findsNothing,
    );
    await tester.scrollUntilVisible(
      find.text('Other waterbodies'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Other waterbodies'), findsOneWidget);
    expect(find.text('Activity index'), findsNothing);
  });

  appTest('with location off the button opens the location settings', (
    tester,
  ) async {
    // Found on a phone: the button did nothing while location was off.
    location
      ..state = LocationAccess.serviceDisabled
      ..afterLocationSettings = LocationAccess.granted
      ..point = const GridPoint(61, 24);
    adapter
      ..on(
        'GET',
        '/weather/forecast',
        (_) => json(200, {'data': forecastData()}),
      )
      ..on('GET', '/waterbodies/nearby', (_) => json(200, nearbyData()))
      ..on('GET', '/weather/alerts', (_) => json(200, alertsData()))
      ..on(
        'GET',
        '/astronomy',
        (o) => json(200, {
          'data': astronomyData(o.queryParameters['date']! as String),
        }),
      );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start without an account'));
    await tester.tap(find.text('Start without an account'));
    await tester.pumpAndSettle();

    expect(find.text('Turn on location on your phone.'), findsOneWidget);
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();

    expect(location.locationSettingsOpened, 1);
    expect(location.requests, 0);
    await tester.scrollUntilVisible(
      find.textContaining('1.5\u00a0°C'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('1.5\u00a0°C'), findsOneWidget);
  });

  appTest('without a position the user can retry by pulling down', (
    tester,
  ) async {
    location.state = LocationAccess.granted;
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Start without an account'));
    await tester.tap(find.text('Start without an account'));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not determine your location. Try again outdoors.'),
      findsOneWidget,
    );
    expect(find.text('Getting the weather…'), findsNothing);

    location.point = const GridPoint(61, 24);
    adapter
      ..on(
        'GET',
        '/weather/forecast',
        (_) => json(200, {'data': forecastData()}),
      )
      ..on('GET', '/waterbodies/nearby', (_) => json(200, nearbyData()))
      ..on('GET', '/weather/alerts', (_) => json(200, alertsData()))
      ..on(
        'GET',
        '/astronomy',
        (o) => json(200, {
          'data': astronomyData(o.queryParameters['date']! as String),
        }),
      );
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.textContaining('1.5\u00a0°C'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('1.5\u00a0°C'), findsOneWidget);
    await tester.fling(find.byType(ListView).first, const Offset(0, 900), 2000);
    await tester.pumpAndSettle();
    expect(find.text('Pyhäjärvi'), findsOneWidget);

    // Found on a phone: location turned off later read "try outdoors".
    location
      ..point = null
      ..state = LocationAccess.serviceDisabled;
    await tester.fling(find.byType(ListView), const Offset(0, 1200), 2000);
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Turn on location on your phone.'), findsOneWidget);
    expect(
      find.text('Could not determine your location. Try again outdoors.'),
      findsNothing,
    );
    await tester.dragUntilVisible(
      find.textContaining('1.5\u00a0°C'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    expect(
      find.textContaining('1.5\u00a0°C'),
      findsOneWidget,
      reason: 'saved copy stays',
    );
  });

  appTest('signing in with guest data asks whether to move it', (tester) async {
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

    expect(find.text('Weather for your place'), findsOneWidget);
    final ops = await db.select(db.outbox).get();
    expect(ops.single.entity, 'preferences');
    expect(ops.single.recordId, _account.id);
    expect(jsonDecode(ops.single.data), {
      'units': {'temperature': 'f'},
    });
  });

  appTest('a form error disappears as soon as the field is fixed', (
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

  appTest('the welcome screen is translated into Russian', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ru')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Ваш умный помощник на рыбалке'), findsOneWidget);
  });

  appTest(
    'fresh AI order overrides activity and expires without a technical caption',
    (tester) async {
      await signIn(verified: true);
      var now = DateTime.utc(2026, 12, 2, 12);
      location
        ..state = LocationAccess.granted
        ..point = const GridPoint(61, 24);
      final ranking = rankingDelivery(until: '2026-12-02T12:00:02Z');
      ((ranking['ranking']! as List)[0] as Map)['waterbody_id'] = 'w-near';
      ((ranking['ranking']! as List)[1] as Map)['waterbody_id'] = 'w-far';
      adapter
        ..on('GET', '/waterbodies/nearby', (_) => json(200, nearbyData()))
        ..on(
          'GET',
          '/weather/forecast',
          (_) => json(200, {'data': forecastData()}),
        )
        ..on(
          'GET',
          '/recommendations/ranking',
          (_) => json(200, {'data': ranking}),
        );
      await tester.pumpWidget(
        app(activity: {'w-near': 50, 'w-far': 85}, clock: () => now),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offered-w-near')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('offered-w-near')), findsOneWidget);
      expect(find.textContaining('AI order'), findsOneWidget);
      now = DateTime.utc(2026, 12, 2, 12, 0, 2);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('offered-w-far')), findsOneWidget);
      expect(
        find.text('Order by current experimental activity index'),
        findsNothing,
      );
      expect(
        adapter.requests.where(
          (r) => r.method == 'POST' && r.path.contains('recommendations'),
        ),
        isEmpty,
      );
    },
  );

  appTest('a signed-in user opens the home screen without a network', (
    tester,
  ) async {
    await signIn(verified: true);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Weather for your place'), findsOneWidget);
  });

  appTest('an unverified account is asked for the email code', (tester) async {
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

Future<void> waitForStartupImage(WidgetTester tester) async {
  final image = find.descendant(
    of: find.byType(SplashScreen),
    matching: find.byType(RawImage),
  );
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
    if (image.evaluate().isEmpty ||
        tester.widget<RawImage>(image).image != null) {
      break;
    }
  }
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

/// Unmounts the app at the end so drift can close its query streams (it
/// does that on a zero-length timer).
void appTest(String description, WidgetTesterCallback body) =>
    testWidgets(description, (tester) async {
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 1));
      }
    });

class _UtcTimezone extends DeviceTimezone {
  const new();
  @override
  Future<String?> read() async => 'UTC';
}
