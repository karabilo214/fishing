import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/map/data/map_facts_providers.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/waterbody_card.dart';
import 'package:fishtactix/features/map/presentation/waterbody_details_screen.dart';
import 'package:fishtactix/features/recommendations/data/device_timezone.dart';
import 'package:fishtactix/features/recommendations/data/recommendation_clock.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendations_section.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/features/weather/presentation/weather_controller.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/fake_adapter.dart';
import '../weather/weather_fixtures.dart';

const _id = '11111111-1111-4111-8111-111111111111';
const RiverSection _section = (latitude: 61.1, longitude: 24.1);
final _stored = DateTime.utc(2026, 11, 27, 12);

WaterbodyFacts _facts({
  bool known = false,
  RiverSection? section,
  WaterbodyKind kind = WaterbodyKind.lake,
}) => WaterbodyFacts(
  summary: const WaterbodySummary(id: _id, name: 'Test Lake', distanceM: null),
  depths: WaterbodyDepths.fromJson({
    'mode': 'C',
    'mean_depth': null,
    'deepest_zone': null,
    'datasets': <Object?>[],
    'zones': {'type': 'FeatureCollection', 'features': <Object?>[]},
  }),
  fetchedAt: _stored,
  details: known
      ? WaterbodyDetails(
          kind: kind,
          areaM2: 1000000,
          centroidLatitude: 61,
          centroidLongitude: 24,
        )
      : null,
  weather: known ? ForecastFacts.fromJson(forecastData()) : null,
  weatherFetchedAt: known ? _stored : null,
  section: section,
);

void main() => waterbodyDetailsTests();

void waterbodyDetailsTests() {
  Future<void> show(
    WidgetTester tester, {
    WaterbodyFacts? facts,
    Stream<WaterbodyFacts?>? stream,
    GridPoint? origin,
    SavedTravelEstimate? route,
    RiverSection? section,
    RiverSection? point,
    String language = 'en',
    double scale = 1,
    bool entry = false,
    AppDatabase? db,
    FakeAdapter? adapter,
    String? analysisOwner,
    VoidCallback? onClose,
    void Function(TravelSelection)? onTravelScope,
  }) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final localizations = await AppLocalizations.delegate.load(
      Locale(language),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          if (db != null) appDatabaseProvider.overrideWithValue(db),
          fishingOwnerProvider.overrideWithValue('guest'),
          activeFishingSessionProvider.overrideWith(
            (ref, owner) => Stream.value(null),
          ),
          if (adapter != null)
            apiClientProvider.overrideWithValue(
              ApiClient(
                Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
                  ..httpClientAdapter = adapter,
              ),
            ),
          deviceTimezoneProvider.overrideWithValue(const _UtcTimezone()),
          waterbodyFactsProvider.overrideWith(
            (ref, selection) => stream ?? Stream.value(facts),
          ),
          favoritesOwnerProvider.overrideWithValue(analysisOwner ?? 'guest'),
          isFavoriteProvider.overrideWith((ref, key) => Stream.value(false)),
          savedTravelProvider.overrideWith((ref, selection) {
            onTravelScope?.call(selection);
            return Stream.value(route);
          }),
          displayUnitsProvider.overrideWithValue(
            const AsyncData(DisplayUnits()),
          ),
          weatherFactsProvider.overrideWith(
            (ref) => Stream.value(
              origin == null ? null : WeatherFacts(point: origin),
            ),
          ),
          recommendationOwnerProvider.overrideWithValue(analysisOwner),
          recommendationClockProvider.overrideWithValue(
            () => DateTime.utc(2026, 12, 2, 12),
          ),
          hybridBundleProvider.overrideWith(
            (ref) => Completer<HybridBundle>().future,
          ),
          activityClockProvider.overrideWith(
            (ref) => Stream.value(DateTime.utc(2026, 12, 2, 12)),
          ),
          surfaceTemperatureProvider.overrideWith(
            (ref, id) => Stream.value(null),
          ),
          sectionSurfaceTemperatureProvider.overrideWith(
            (ref, point) => Stream.value(null),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: Locale(language),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => entry
                ? Scaffold(
                    body: SingleChildScrollView(
                      child: WaterbodyCard(
                        summary: facts!.summary,
                        depths: facts.depths,
                        format: MeasurementFormatter(
                          units: const DisplayUnits(),
                          l10n: localizations,
                        ),
                        onClose: onClose ?? () {},
                        details: facts.details,
                        distanceM: 2400,
                        weather: facts.weather,
                        section: section,
                        selectedPoint: point ?? section,
                        onOpenDetails: () => Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => WaterbodyDetailsScreen(
                              waterbodyId: _id,
                              section: section,
                              selectedPoint: point ?? section,
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : WaterbodyDetailsScreen(waterbodyId: _id, section: section),
          ),
        ),
      ),
    );
    if (stream == null) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  }

  testWidgets(
    'main card has concise weather and start below it; detail owns history',
    (tester) async {
      await show(tester, facts: _facts(known: true), entry: true);
      expect(
        find.byKey(const ValueKey('missing-measured-depths')),
        findsNothing,
      );
      expect(find.text('Not for navigation'), findsNothing);
      expect(find.byIcon(Icons.water_outlined), findsNothing);
      expect(find.byIcon(Icons.near_me_outlined), findsNothing);
      expect(
        find.byKey(const ValueKey('waterbody-wind-direction')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.north), findsOneWidget);
      expect(find.textContaining('SW'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('fishing-entry'))).width,
        greaterThan(280),
      );
      expect(find.byIcon(Icons.water_drop_outlined), findsOneWidget);
      expect(find.byIcon(Icons.thermostat_outlined), findsNothing);
      expect(find.text('Weather data from MET Norway'), findsNothing);
      expect(find.byType(RecommendationsSection), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byType(RecommendationsSection),
          matching: find.byType(Card),
        ),
        findsNothing,
      );
      expect(
        tester
            .widget<RecommendationsSection>(find.byType(RecommendationsSection))
            .embedded,
        isFalse,
      );
      expect(
        find.descendant(
          of: find.byType(RecommendationsSection),
          matching: find.byType(Card),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<HybridForecastPanel>(find.byType(HybridForecastPanel))
            .showHistory,
        isFalse,
      );
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('fishing-entry'))).dy,
        greaterThan(
          tester
              .getTopLeft(
                find.byKey(const ValueKey('waterbody-wind-direction')),
              )
              .dy,
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open-waterbody-details')));
      await tester.pumpAndSettle();
      expect(find.byType(RecommendationsSection), findsNothing);
      final forecast = tester.widget<HybridForecastPanel>(
        find.byType(HybridForecastPanel),
      );
      expect(forecast.afterIndex, isNotNull);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('fishing-entry'))).dy,
        greaterThan(tester.getTopLeft(find.byType(HybridForecastPanel)).dy),
      );
      expect(find.byIcon(Icons.thermostat_outlined), findsOneWidget);
      expect(find.text('Weather data from MET Norway'), findsNothing);
      expect(
        tester
            .widget<HybridForecastPanel>(find.byType(HybridForecastPanel))
            .showHistory,
        isTrue,
      );
      await close(tester);
    },
  );

  testWidgets(
    'unknown facts do not claim there is no road or that fishing is allowed',
    (tester) async {
      await show(tester, facts: _facts());
      expect(find.text('Type unknown'), findsWidgets);
      expect(find.text('Travel time is unavailable.'), findsNothing);
      expect(find.text('Weather data is unavailable.'), findsNothing);
      expect(find.text('No road route found'), findsNothing);
      expect(find.text('No data'), findsNothing);
      expect(find.text('Sign in to get personal AI analysis.'), findsNothing);
      expect(find.text('Get analysis · 1 request'), findsNothing);
      await close(tester);
    },
  );

  testWidgets('saved route and weather retain their dates and attribution', (
    tester,
  ) async {
    TravelSelection? watched;
    await show(
      tester,
      facts: _facts(known: true),
      origin: const GridPoint(61, 24),
      route: SavedTravelEstimate(
        estimate: const TravelEstimate(
          distanceM: 18000,
          durationS: 1460,
          attribution: 'Routing fixture',
          provider: 'fixture',
        ),
        fetchedAt: _stored,
      ),
      onTravelScope: (scope) => watched = scope,
    );
    expect(watched?.ownerId, 'guest');
    expect(watched?.id, _id);
    expect(watched?.from, const GridPoint(61, 24));
    expect(find.text('25 min · 18\u00a0km'), findsOneWidget);
    expect(find.text('Routing fixture'), findsOneWidget);
    expect(find.textContaining('Route saved:'), findsOneWidget);
    expect(find.textContaining('Weather saved:'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a zero route never invents five minutes of travel', (
    tester,
  ) async {
    await show(
      tester,
      facts: _facts(),
      origin: const GridPoint(61, 24),
      route: SavedTravelEstimate(
        estimate: const TravelEstimate(distanceM: 0, durationS: 0),
        fetchedAt: _stored,
      ),
    );
    expect(find.text('0 min · 0\u00a0km'), findsOneWidget);
    expect(find.text('5 min · 0\u00a0km'), findsNothing);
    await close(tester);
  });

  testWidgets('a known missing route is distinct from an unavailable route', (
    tester,
  ) async {
    await show(
      tester,
      facts: _facts(),
      origin: const GridPoint(61, 24),
      route: SavedTravelEstimate(
        estimate: const TravelEstimate(distanceM: null, durationS: null),
        fetchedAt: _stored,
      ),
    );
    expect(find.text('No road route found'), findsWidgets);
    expect(find.text('Travel time is unavailable.'), findsNothing);
    await close(tester);
  });

  testWidgets('clearing the local record removes the displayed facts', (
    tester,
  ) async {
    final controller = StreamController<WaterbodyFacts?>();
    addTearDown(controller.close);
    await show(tester, stream: controller.stream);
    controller.add(_facts());
    await tester.pumpAndSettle();
    expect(find.text('Test Lake'), findsOneWidget);
    controller.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Test Lake'), findsNothing);
    expect(find.text('No data'), findsNothing);
    expect(find.text('AI recommendations'), findsNothing);
    await close(tester);
  });

  testWidgets(
    'opening and closing details preserves the original card and section',
    (tester) async {
      var clears = 0;
      TravelSelection? watched;
      await show(
        tester,
        facts: _facts(section: _section),
        section: _section,
        origin: const GridPoint(61, 24),
        entry: true,
        onClose: () => clears++,
        onTravelScope: (scope) => watched = scope,
      );
      await tester.tap(find.byKey(const ValueKey('open-waterbody-details')));
      await tester.pumpAndSettle();
      expect(find.byType(WaterbodyDetailsScreen), findsOneWidget);
      expect(watched?.section, _section);
      expect(
        find.textContaining('not the selected river section'),
        findsNothing,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('open-waterbody-details')),
        findsOneWidget,
      );
      expect(clears, 0);
      await close(tester);
    },
  );

  for (final kind in [WaterbodyKind.lake, WaterbodyKind.river]) {
    testWidgets(
      'main $kind card uses selected point on explicit analysis tap',
      (tester) async {
        const owner = '22222222-2222-4222-8222-222222222222';
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'account',
                value: jsonEncode({'id': owner, 'email_verified': true}),
              ),
            );
        final adapter = FakeAdapter()
          ..on('GET', '/recommendations', (_) => json(200, {'data': null}))
          ..on(
            'POST',
            '/recommendations/generate',
            (_) => json(503, {
              'code': 'ai_provider_unavailable',
              'title': 'AI disabled in widget test',
            }),
          );
        await show(
          tester,
          facts: _facts(
            known: true,
            section: kind == WaterbodyKind.river ? _section : null,
            kind: kind,
          ),
          section: kind == WaterbodyKind.river ? _section : null,
          point: _section,
          db: db,
          adapter: adapter,
          analysisOwner: owner,
          entry: true,
        );
        expect(
          find.textContaining('not the selected river section'),
          findsNothing,
        );
        expect(adapter.requests, hasLength(1));
        final query = adapter.requests.single.queryParameters;
        expect(query['waterbody_id'], _id);
        expect(query['selected_point'], {
          'latitude': _section.latitude,
          'longitude': _section.longitude,
        });
        expect(query.keys.toSet(), {
          'waterbody_id',
          'date',
          'timezone',
          'language',
          'selected_point',
        });
        final button = find.text('Get analysis · 1 request');
        await tester.scrollUntilVisible(button, 200);
        await tester.tap(button);
        await tester.pumpAndSettle();
        final posts = adapter.requests
            .where((request) => request.method == 'POST')
            .toList();
        expect(posts, hasLength(1));
        expect(posts.single.path, '/recommendations/generate');
        final data = posts.single.data as Map;
        expect(data['waterbody_id'], _id);
        expect(data['selected_point'], {
          'latitude': _section.latitude,
          'longitude': _section.longitude,
        });
        expect(data.keys.toSet(), {
          'waterbody_id',
          'date',
          'timezone',
          'language',
          'selected_point',
        });
        expect(
          find.text('The request failed; no quota was consumed.'),
          findsOneWidget,
        );
        await close(tester);
      },
    );
  }

  for (final language in ['en', 'de', 'ru', 'uk']) {
    testWidgets(
      'large text on a narrow $language full card does not overflow',
      (tester) async {
        await show(
          tester,
          facts: _facts(known: true),
          language: language,
          scale: 2,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(WaterbodyDetailsScreen), findsOneWidget);
        await close(tester);
      },
    );
  }
}

class _UtcTimezone extends DeviceTimezone {
  const new();
  @override
  Future<String?> read() async => 'UTC';
}
