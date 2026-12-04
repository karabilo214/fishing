import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/features/trips/presentation/trip_planning_form.dart';
import 'package:fishtactix/features/trips/presentation/trip_planning_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

TripDraft draft() => TripDraft(
  id: '34f84144-329b-4ef7-9ac4-85cc498ba331',
  ownerId: 'guest',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);
void main() {
  testWidgets('guest edits map point through SQLite and manual time survives', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) => handler.resolve(
          Response<Map<String, Object?>>(
            requestOptions: request,
            statusCode: 200,
            data: {
              'data': {'places': <Object?>[]},
            },
          ),
        ),
      ),
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiClientProvider.overrideWithValue(ApiClient(dio)),
        tripOwnerProvider.overrideWithValue('guest'),
      ],
    );
    addTearDown(container.dispose);
    final selected = Completer<TripPlace?>();
    final value = draft().copyWith(plannedTravelSeconds: 90061);
    expect(await container.read(tripsRepositoryProvider).save(value), isTrue);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TripPlanningScreen(
            draftId: value.id,
            onPickPoint: (context, {required title, initialPoint}) =>
                selected.future,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose on map').first);
    await container
        .read(tripsRepositoryProvider)
        .save(
          value.copyWith(
            destination: TripPlace(
              point: TripGeoPoint(51, 31),
              label: 'Remote destination',
            ),
            plannedTravelSeconds: 90062,
          ),
        );
    selected.complete(
      TripPlace(point: TripGeoPoint(50, 30), label: 'Chosen lake'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Chosen lake'), findsOneWidget);
    final saved = await container
        .read(tripsRepositoryProvider)
        .watch('guest', value.id)
        .first;
    expect(saved!.origin!.point, TripGeoPoint(50, 30));
    expect(saved.plannedTravelSeconds, 90062);
    expect(saved.destination!.label, 'Remote destination');
    expect(saved.origin!.timezoneId, isNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('draft JSON retains date-only planning and guest owner', () {
    final value = draft().copyWith(
      departureDate: TripLocalDate(2026, 12, 2),
      plannedTravelSeconds: 90061,
      stayPeriod: TripLocalDateRange(
        start: TripLocalDate(2026, 12, 3),
        endExclusive: TripLocalDate(2026, 12, 8),
      ),
    );
    final restored = TripDraft.fromJson(
      jsonDecode(jsonEncode(value.toJson())) as Map<String, Object?>,
    );
    expect(restored.toJson(), value.toJson());
    expect(restored.departureDate!.iso, '2026-12-02');
    expect(
      restored.copyWith(clearPlannedTravel: true).plannedTravelSeconds,
      isNull,
    );
  });
  test('date input does not invent an hour and rejects invalid dates', () {
    expect(() => TripLocalDate.parse('2026-02-30'), throwsFormatException);
    expect(
      () => TripLocalDate.parse('2026-12-02T00:00:00Z'),
      throwsFormatException,
    );
    for (final hours in [23, 25]) {
      final window = TripUtcWindow(
        startAt: DateTime.utc(2026),
        endAt: DateTime.utc(2026).add(Duration(hours: hours)),
        timezoneId: 'Europe/Berlin',
      );
      final shifted = window.shifted(
        const Duration(hours: 30),
        destinationTimezoneId: 'Europe/Kyiv',
      );
      expect(shifted.endAt.difference(shifted.startAt), Duration(hours: hours));
    }
  });
  test('arrival adapter preserves resolver date range and manual basis', () {
    final json = <String, Object?>{
      'status': 'available',
      'basis': 'manual',
      'earliest_at': '2026-12-03T01:00:00Z',
      'latest_exclusive_at': '2026-12-04T01:00:00Z',
      'destination_local_start_date': '2026-12-03',
      'destination_local_end_exclusive_date': '2026-12-05',
      'reason': null,
    };
    final arrival = TripArrivalDates.fromJson(json);
    expect(arrival.basis, TripArrivalBasis.manual);
    expect(arrival.destinationDates!.lastDate.iso, '2026-12-04');
    expect(
      TripArrivalDates.fromJson(arrival.toJson()).destinationDates!.start.iso,
      '2026-12-03',
    );
    expect(
      () => TripArrivalDates.fromJson({
        ...json,
        'latest_exclusive_at': '2026-12-03T01:00:00Z',
      }),
      throwsFormatException,
    );
  });

  test('fact context excludes labels but includes coordinates and dates', () {
    TripPlace place(String label, double latitude) =>
        TripPlace(point: TripGeoPoint(latitude, 30), label: label);
    final first = draft().copyWith(origin: place('First', 50));
    expect(
      first.copyWith(origin: place('Renamed', 50)).factContextKey,
      first.factContextKey,
    );
    expect(
      first.copyWith(origin: place('First', 51)).factContextKey,
      isNot(first.factContextKey),
    );
    expect(
      first.copyWith(departureDate: TripLocalDate(2026, 12, 2)).factContextKey,
      isNot(first.factContextKey),
    );
  });

  test('road zero is available; missing road is not no route', () {
    final zero = TripRoadEstimate.fromJson(const {
      'status': 'available',
      'duration_seconds': 0,
      'distance_m': 0,
    });
    expect(zero.durationSeconds, 0);
    expect(
      TripRoadEstimate.fromJson(const {'status': 'unavailable'}).status,
      TripRoadStatus.unavailable,
    );
    expect(
      TripRoadEstimate.fromJson(const {'status': 'no_route'}).status,
      TripRoadStatus.noRoute,
    );
    expect(
      () => TripRoadEstimate.fromJson(const {'status': 'available'}),
      throwsFormatException,
    );
  });
  testWidgets(
    'narrow large-text form preserves manual duration and explicit unknowns',
    (tester) async {
      tester.view.physicalSize = const Size(360, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var clicks = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: TripPlanningForm(
                  draft: draft().copyWith(plannedTravelSeconds: 90061),
                  onChooseOriginOnMap: () => clicks++,
                  onChooseDestinationOnMap: () {},
                  onChooseDepartureDate: () {},
                  onChooseStayPeriod: () {},
                  onChooseTravelDuration: () {},
                  onClearTravelDuration: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Time zone is not determined.'), findsNothing);
      await tester.tap(find.text('Choose on map').first);
      expect(clicks, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
