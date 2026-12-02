import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_forecast.dart';
import 'package:fishtactix/features/trips/domain/trip_preview.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/features/trips/presentation/trip_forecast_view.dart';
import 'package:fishtactix/features/trips/presentation/trip_planning_screen.dart';
import 'package:fishtactix/features/trips/presentation/trips_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'trip_forecast_test.dart' show fixture;

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late TripDraft draft;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tripOwnerProvider.overrideWithValue('guest'),
        displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
      ],
    );
    draft = TripDraft(
      id: '34f84144-329b-4ef7-9ac4-85cc498ba331',
      ownerId: 'guest',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    await container.read(tripsRepositoryProvider).save(draft);
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });
  Widget app(Widget home) => UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
  testWidgets('a pending point edit cannot resurrect a deleted plan', (
    tester,
  ) async {
    final selected = Completer<TripPlace?>();
    var requests = 0;
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests++;
          handler.resolve(
            Response<Map<String, Object?>>(
              requestOptions: request,
              statusCode: 200,
              data: {
                'data': {'places': <Object?>[]},
              },
            ),
          );
        },
      ),
    );
    container.dispose();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tripOwnerProvider.overrideWithValue('guest'),
        displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
        apiClientProvider.overrideWithValue(ApiClient(dio)),
      ],
    );
    await tester.pumpWidget(
      app(
        TripPlanningScreen(
          draftId: draft.id,
          onPickPoint: (context, {required title, initialPoint}) =>
              selected.future,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose on map').first);
    await container.read(tripsRepositoryProvider).delete('guest', draft.id);
    selected.complete(TripPlace(point: TripGeoPoint(50, 30)));
    await tester.pumpAndSettle();
    expect(
      await container
          .read(tripsRepositoryProvider)
          .watch('guest', draft.id)
          .first,
      isNull,
    );
    expect(requests, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('empty draft does not claim a selected point', (tester) async {
    await tester.pumpWidget(app(const TripsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Place not selected'), findsOneWidget);
    expect(find.text('Selected point'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'guest can cancel and confirm deletion of an existing local plan',
    (tester) async {
      await db
          .into(db.tripFactSnapshots)
          .insert(
            TripFactSnapshotsCompanion.insert(
              ownerId: 'guest',
              tripId: draft.id,
              contextKey: 'cached',
              payload: '{}',
              fetchedAt: DateTime.utc(2026),
            ),
          );
      await tester.pumpWidget(app(const TripsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        await container
            .read(tripsRepositoryProvider)
            .watch('guest', draft.id)
            .first,
        isNotNull,
      );
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete trip'));
      await tester.pumpAndSettle();
      expect(
        await container
            .read(tripsRepositoryProvider)
            .watch('guest', draft.id)
            .first,
        isNull,
      );
      expect(find.text('No trips yet.'), findsOneWidget);
      expect(await db.select(db.tripFactSnapshots).get(), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'selected stay forecast remains available alongside arrival forecast',
    (tester) async {
      final forecast = TripForecastWindow.fromJson(fixture());
      final preview = TripPreview(
        road: TripRoadEstimate(status: TripRoadStatus.unavailable),
        arrival: TripArrivalDates(status: TripArrivalStatus.unavailable),
        stayForecast: forecast,
        afterArrivalForecast: forecast,
        uncertainUntilAt: null,
      );
      await tester.pumpWidget(
        app(
          Scaffold(
            body: SingleChildScrollView(
              child: TripForecastView(preview: preview),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Forecast for your selected stay dates'),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.text('Forecast for your selected stay dates'),
      );
      await tester.tap(find.text('Forecast for your selected stay dates'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('trip-forecast-day-2026-10-25')),
        findsNWidgets(2),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
