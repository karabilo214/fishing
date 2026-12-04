import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/features/trips/presentation/trip_planning_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'discarded reverse response never restores an older selected point',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.syncState)
          .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
      final request = Completer<void>();
      final response = Completer<void>();
      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            request.complete();
            await response.future;
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'data': {'places': <Object?>[]},
                },
              ),
            );
          },
        ),
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          tripOwnerProvider.overrideWithValue('guest'),
          apiClientProvider.overrideWithValue(ApiClient(dio)),
        ],
      );
      addTearDown(container.dispose);
      final draft = TripDraft(
        id: '34f84144-329b-4ef7-9ac4-85cc498ba331',
        ownerId: 'guest',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final repository = container.read(tripsRepositoryProvider);
      await repository.save(draft);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TripPlanningScreen(
              draftId: draft.id,
              onPickPoint: (context, {required title, initialPoint}) async =>
                  TripPlace(point: TripGeoPoint(50, 30), label: 'Chosen point'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose on map').first);
      await tester.pump();
      for (var i = 0; i < 100 && !request.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(request.isCompleted, isTrue);
      final selected = await repository.watch('guest', draft.id).first;
      expect(selected!.origin!.point, TripGeoPoint(50, 30));
      await repository.save(
        selected.copyWith(
          origin: TripPlace(
            point: TripGeoPoint(51, 31),
            label: 'Newer remote point',
          ),
        ),
      );
      response.complete();
      await tester.pumpAndSettle();
      final latest = await repository.watch('guest', draft.id).first;
      expect(latest!.origin!.point, TripGeoPoint(51, 31));
      expect(find.textContaining('Newer remote point'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('map selection persists timezone and displays it with address', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    final request = Completer<void>();
    final response = Completer<void>();
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          request.complete();
          await response.future;
          handler.resolve(
            Response<Map<String, Object?>>(
              requestOptions: options,
              statusCode: 200,
              data: {
                'data': {
                  'places': [
                    TripPlace(
                      point: TripGeoPoint(50, 30),
                      label: 'Resolved address',
                      timezoneId: 'Europe/Kyiv',
                      sourceId: 'geoapify-geocoding-v1',
                      attribution: 'Geoapify',
                    ).toJson(),
                  ],
                },
              },
            ),
          );
        },
      ),
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tripOwnerProvider.overrideWithValue('guest'),
        apiClientProvider.overrideWithValue(ApiClient(dio)),
      ],
    );
    addTearDown(container.dispose);
    final draft = TripDraft(
      id: '34f84144-329b-4ef7-9ac4-85cc498ba331',
      ownerId: 'guest',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final repository = container.read(tripsRepositoryProvider);
    await repository.save(draft);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TripPlanningScreen(
            draftId: draft.id,
            onPickPoint: (context, {required title, initialPoint}) async =>
                TripPlace(point: TripGeoPoint(50, 30), label: 'Chosen point'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose on map').first);
    await tester.pump();
    for (var i = 0; i < 100 && !request.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(request.isCompleted, isTrue);
    final selected = await repository.watch('guest', draft.id).first;
    expect(selected!.origin!.point, TripGeoPoint(50, 30));
    response.complete();
    await tester.pumpAndSettle();
    final latest = await repository.watch('guest', draft.id).first;
    expect(latest!.origin!.point, TripGeoPoint(50, 30));
    expect(latest.origin!.timezoneId, 'Europe/Kyiv');
    expect(find.text('Resolved address · Europe/Kyiv'), findsOneWidget);
    expect(find.text('Time zone is not determined.'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'search without timezone resolves exact point before arrival calculation',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.syncState)
          .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
      final request = Completer<void>();
      final response = Completer<void>();
      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            request.complete();
            await response.future;
            handler.resolve(
              Response<Map<String, Object?>>(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'data': {
                    'places': [
                      TripPlace(
                        point: TripGeoPoint(50, 30),
                        label: 'Resolved address',
                        timezoneId: 'Europe/Kyiv',
                        sourceId: 'geoapify-geocoding-v1',
                        attribution: 'Geoapify',
                      ).toJson(),
                    ],
                  },
                },
              ),
            );
          },
        ),
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          tripOwnerProvider.overrideWithValue('guest'),
          apiClientProvider.overrideWithValue(ApiClient(dio)),
        ],
      );
      addTearDown(container.dispose);
      final draft = TripDraft(
        id: '34f84144-329b-4ef7-9ac4-85cc498ba331',
        ownerId: 'guest',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      final repository = container.read(tripsRepositoryProvider);
      await repository.save(draft);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TripPlanningScreen(
              draftId: draft.id,
              onPickPoint: (context, {required title, initialPoint}) async =>
                  TripPlace(point: TripGeoPoint(50, 30), label: 'Chosen point'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose on map').first);
      await tester.pump();
      for (var i = 0; i < 100 && !request.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(request.isCompleted, isTrue);
      final selected = await repository.watch('guest', draft.id).first;
      expect(selected!.origin!.point, TripGeoPoint(50, 30));
      response.complete();
      await tester.pumpAndSettle();
      final latest = await repository.watch('guest', draft.id).first;
      expect(latest!.origin!.point, TripGeoPoint(50, 30));
      expect(latest.origin!.timezoneId, 'Europe/Kyiv');
      expect(find.text('Resolved address · Europe/Kyiv'), findsOneWidget);
      expect(find.text('Time zone is not determined.'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
