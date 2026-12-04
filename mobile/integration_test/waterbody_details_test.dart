import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/waterbody_card.dart';
import 'package:fishtactix/features/map/presentation/waterbody_details_screen.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/features/weather/presentation/weather_controller.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/core/network/fake_adapter.dart';
import '../test/features/map/waterbody_details_test.dart'
    show waterbodyDetailsTests;

const _id = '55555555-5555-4555-8555-555555555555';
const _origin = GridPoint(61, 24.1);

/// Synthetic native UI over an in-memory database.
/// No real account or providers.
/// Run with --no-uninstall to retain the installed app and its local database.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  waterbodyDetailsTests();
  testWidgets(
    'full local waterbody card opens offline and returns to selection',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.runAsync(
        () => db
            .into(db.syncState)
            .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1')),
      );
      final adapter = FakeAdapter()
        ..on(
          'GET',
          '/waterbodies/$_id',
          (_) => json(200, {
            'data': {
              'id': _id,
              'name': 'Offline test lake',
              'kind': 'unrecognised_kind',
              'area_m2': 1000000,
              'centroid': {'latitude': 61.01, 'longitude': 24.01},
              'geometry': {
                'type': 'MultiPolygon',
                'coordinates': [
                  [
                    [
                      [24.0, 61.0],
                      [24.02, 61.0],
                      [24.02, 61.02],
                      [24.0, 61.02],
                      [24.0, 61.0],
                    ],
                  ],
                ],
              },
            },
          }),
        )
        ..on(
          'GET',
          '/waterbodies/$_id/depths',
          (_) => json(200, {
            'data': {
              'waterbody_id': _id,
              'mode': 'C',
              'mean_depth': null,
              'deepest_zone': null,
              'datasets': <Object?>[],
              'zones': {'type': 'FeatureCollection', 'features': <Object?>[]},
            },
          }),
        )
        ..on(
          'GET',
          '/waterbodies/$_id/route',
          (_) => json(200, {
            'data': {
              'waterbody_id': _id,
              'mode': 'driving',
              'route': {'distance_m': 5000, 'duration_s': 600},
              'provider': 'native-test-route',
              'attribution': 'Synthetic road source',
            },
          }),
        );
      final api = ApiClient(
        Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
          ..httpClientAdapter = adapter,
      );
      final repo = MapRepository(
        db,
        api,
        isOwner: (owner) => owner == guestUserId,
        clock: () => DateTime.utc(2026, 12, 2, 12),
      );
      addTearDown(repo.dispose);
      final facts = await tester.runAsync(
        () => repo.fetchAt(
          61.01,
          24.01,
          candidate: const WaterbodySummary(
            id: _id,
            name: 'Offline test lake',
            distanceM: 0,
          ),
        ),
      );
      expect(facts, isNotNull);
      await tester.runAsync(
        () => repo.travel(_id, _origin, ownerId: guestUserId),
      );
      adapter.routes.clear();
      adapter.requests.clear();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            apiClientProvider.overrideWithValue(api),
            mapRepositoryProvider.overrideWithValue(repo),
            displayUnitsProvider.overrideWithValue(
              const AsyncData(DisplayUnits()),
            ),
            favoritesOwnerProvider.overrideWithValue(guestUserId),
            recommendationOwnerProvider.overrideWithValue(null),
            weatherFactsProvider.overrideWith(
              (ref) => Stream.value(const WeatherFacts(point: _origin)),
            ),
            hybridBundleProvider.overrideWith(
              (ref) => Completer<HybridBundle>().future,
            ),
            surfaceTemperatureProvider.overrideWith(
              (ref, id) => Stream.value(null),
            ),
            sectionSurfaceTemperatureProvider.overrideWith(
              (ref, point) => Stream.value(null),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              appBar: AppBar(title: const Text('Native selection fixture')),
              body: Builder(
                builder: (context) => SingleChildScrollView(
                  child: WaterbodyCard(
                    summary: facts!.summary,
                    depths: facts.depths,
                    details: facts.details,
                    format: MeasurementFormatter(
                      units: const DisplayUnits(),
                      l10n: AppLocalizations.of(context),
                    ),
                    onClose: () {},
                    onOpenDetails: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const WaterbodyDetailsScreen(
                          waterbodyId: _id,
                          offline: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open-waterbody-details')));
      await tester.pumpAndSettle();
      for (
        var attempt = 0;
        attempt < 30 && find.text('Type unknown').evaluate().isEmpty;
        attempt++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Waterbody details'), findsOneWidget);
      expect(find.text('Type unknown'), findsWidgets);
      expect(find.text('Weather data is unavailable.'), findsNothing);
      expect(find.byIcon(Icons.water_drop_outlined), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Synthetic road source'), 200);
      expect(find.text('Synthetic road source'), findsOneWidget);
      if (const bool.fromEnvironment('WATERBODY_DETAILS_VISUAL_HOLD')) {
        debugPrint('Waterbody details visual ready');
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 20)),
        );
      }
      expect(find.text('Sign in to get personal AI analysis.'), findsNothing);
      expect(find.text('Get analysis · 1 request'), findsNothing);
      expect(adapter.requests, isEmpty);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Native selection fixture'), findsOneWidget);
      expect(find.text('Offline test lake'), findsOneWidget);
      expect(
        await tester.runAsync(() => db.select(db.waterbodyCards).get()),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1));
    },
  );
}
