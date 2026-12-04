import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/trips/data/trip_preview_repository.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/features/trips/presentation/trip_planning_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/core/network/fake_adapter.dart';
import '../test/features/trips/trip_forecast_test.dart' as forecast_fixture;

/// Synthetic in-memory native scenario. Run with --no-uninstall.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'private trip stays offline with date-only arrival and source data',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final plan = TripDraft(
        id: '00000000-0000-4000-8000-000000000001',
        ownerId: 'guest',
        createdAt: DateTime.utc(2026, 10, 24),
        updatedAt: DateTime.utc(2026, 10, 24),
        origin: TripPlace(
          point: TripGeoPoint(52.5, 13.4),
          label: 'Berlin',
          timezoneId: 'Europe/Berlin',
        ),
        destination: TripPlace(
          point: TripGeoPoint(60, 10),
          label: 'Lake — synthetic scenario',
          timezoneId: 'Europe/Oslo',
        ),
        departureDate: TripLocalDate(2026, 10, 24),
        plannedTravelSeconds: 86400,
        stayPeriod: TripLocalDateRange(
          start: TripLocalDate(2026, 10, 25),
          endExclusive: TripLocalDate(2026, 10, 26),
        ),
      );
      final forecast = forecast_fixture.fixture();
      (forecast['requested_period']! as Map<String, Object?>)['timezone'] =
          'Europe/Oslo';
      final response = <String, Object?>{
        'schema_version': 'trip-preview/v1',
        'road': {
          'status': 'available',
          'duration_seconds': 7200,
          'distance_m': 100000,
          'provider': 'synthetic-route',
          'attribution': 'Synthetic road source',
          'fetched_at': '2026-10-24T12:00:00Z',
        },
        'arrival': {
          'status': 'available',
          'basis': 'manual',
          'earliest_at': '2026-10-24T22:00:00Z',
          'latest_exclusive_at': '2026-10-25T22:00:00Z',
          'destination_local_start_date': '2026-10-25',
          'destination_local_end_exclusive_date': '2026-10-26',
          'reason': null,
        },
        'stay_forecast': {
          'status': 'available',
          'window': forecast,
          'reason': null,
        },
        'after_arrival_forecast': {
          'status': 'available',
          'window': forecast,
          'reason': null,
          'uncertain_until_at': '2026-10-25T22:00:00Z',
        },
      };
      await tester.runAsync(() async {
        await db
            .into(db.syncState)
            .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
        await db
            .into(db.tripDrafts)
            .insert(
              TripDraftsCompanion.insert(
                ownerId: 'guest',
                id: plan.id,
                payload: jsonEncode(plan.toJson()),
                updatedAt: plan.updatedAt,
              ),
            );
        await db
            .into(db.tripFactSnapshots)
            .insert(
              TripFactSnapshotsCompanion.insert(
                ownerId: 'guest',
                tripId: plan.id,
                contextKey: plan.factContextKey,
                payload: jsonEncode(response),
                fetchedAt: plan.updatedAt,
              ),
            );
      });
      final adapter = FakeAdapter()
        ..on(
          'POST',
          '/trips/places/search',
          (_) => json(200, {
            'data': {
              'places': [
                {
                  'point': {'latitude': 52.5, 'longitude': 13.4},
                  'label': 'Berlin',
                  'timezone_id': 'Europe/Berlin',
                  'source_id': 'geoapify-geocoding-v1',
                  'source_record_id': 'synthetic-place',
                  'attribution': 'Synthetic Geoapify source',
                  'selection': 'search',
                  'label_kind': 'place_name',
                },
              ],
            },
          }),
        );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          tripOwnerProvider.overrideWithValue('guest'),
          apiClientProvider.overrideWithValue(
            ApiClient(
              Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
                ..httpClientAdapter = adapter,
            ),
          ),
          displayUnitsProvider.overrideWithValue(
            const AsyncData(DisplayUnits()),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.dark(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TripPlanningScreen(draftId: plan.id),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Native SQLite streams may emit after pumpAndSettle becomes idle.
      for (
        var attempt = 0;
        attempt < 100 && find.text('Berlin · Europe/Berlin').evaluate().isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
      }
      expect(find.text('Berlin · Europe/Berlin'), findsOneWidget);
      expect(
        find.text('Lake — synthetic scenario · Europe/Oslo'),
        findsOneWidget,
      );
      expect(adapter.requests, isEmpty);
      await tester.tap(find.text('Search by name').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Berlin');
      await tester.pumpAndSettle();
      expect(adapter.requests, isEmpty);
      await tester.tap(find.text('Search').last);
      await tester.pumpAndSettle();
      final choice = find.widgetWithText(ListTile, 'Berlin');
      expect(choice, findsOneWidget);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(adapter.requests.length, 1);
      final saved = await tester.runAsync(
        () => container
            .read(tripsRepositoryProvider)
            .watch('guest', plan.id)
            .first,
      );
      expect(saved!.plannedTravelSeconds, 86400);
      expect(saved.origin!.sourceId, 'geoapify-geocoding-v1');
      expect(
        await tester.runAsync(
          () => container.read(tripPreviewRepositoryProvider).watch(plan).first,
        ),
        isNotNull,
      );
      expect(tester.takeException(), isNull);
      final day = find.byKey(const ValueKey('trip-forecast-day-2026-10-25'));
      await tester.scrollUntilVisible(
        day,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(day);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('02:00:00+01:00'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('02:00:00+02:00'), findsOneWidget);
      expect(find.text('02:00:00+01:00'), findsOneWidget);
      expect(tester.takeException(), isNull);
      debugPrint('TRIP_PLANNING_NATIVE_READY');
      if (const bool.fromEnvironment('TRIP_PLANNING_VISUAL_HOLD')) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 20)),
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
