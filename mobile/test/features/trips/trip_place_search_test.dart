import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/features/trips/presentation/trip_place_credits.dart';
import 'package:fishtactix/features/trips/presentation/trip_place_search_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('search scrolls in a narrow keyboard viewport with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final draft = TripDraft(
      id: '34f84144-329b-4ef7-9ac4-85cc498ba331',
      ownerId: 'guest',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              viewInsets: const EdgeInsets.only(bottom: 300),
            ),
            child: child!,
          ),
          home: TripPlaceSearchScreen(draft: draft, title: 'Search origin'),
        ),
      ),
    );
    await tester.ensureVisible(find.text('Search'));
    await tester.tap(find.text('Search'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(ListView), findsOneWidget);
  });

  testWidgets('source credits open only fixed provider and copyright URLs', (
    tester,
  ) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: TripPlaceCredits(
            place: TripPlace(
              point: TripGeoPoint(50, 30),
              sourceId: 'geoapify-geocoding-v1',
              attribution: 'https://untrusted.example/private',
            ),
            onOpen: (uri) async {
              opened.add(uri);
              return true;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Powered by Geoapify'));
    await tester.tap(find.text('© OpenStreetMap contributors'));
    expect(opened.map((uri) => uri.toString()), [
      'https://www.geoapify.com/',
      'https://www.openstreetmap.org/copyright',
    ]);
  });

  testWidgets('guest submits once and selects full persisted source metadata', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    var calls = 0;
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          calls++;
          expect(request.path, '/trips/places/search');
          expect((request.data as Map<String, Object?>)['text'], 'Lake name');
          handler.resolve(
            Response<Map<String, Object?>>(
              requestOptions: request,
              statusCode: 200,
              data: {
                'data': {
                  'places': [
                    {
                      'point': {'latitude': 50, 'longitude': 30},
                      'label': 'Lake result',
                      'label_kind': 'place_name',
                      'timezone_id': 'Europe/Kyiv',
                      'source_id': 'geoapify-geocoding-v1',
                      'source_record_id': 'record',
                      'attribution': 'Geoapify credit',
                      'selection': 'search',
                    },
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
    expect(await container.read(tripsRepositoryProvider).save(draft), isTrue);
    TripPlace? selected;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  selected = await Navigator.of(context).push<TripPlace>(
                    MaterialPageRoute(
                      builder: (_) => TripPlaceSearchScreen(
                        draft: draft,
                        title: 'Search origin',
                      ),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Lake name  ');
    await tester.pump();
    expect(calls, 0);
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Lake result'), findsOneWidget);
    expect(find.text('Powered by Geoapify'), findsOneWidget);
    expect((await db.select(db.tripFactSnapshots).get()).length, 1);
    await tester.tap(find.text('Lake result'));
    await tester.pumpAndSettle();
    expect(selected!.selection, TripPlaceSelection.search);
    expect(selected!.sourceRecordId, 'record');
    expect(selected!.timezoneId, 'Europe/Kyiv');
    expect(selected!.labelKind, 'place_name');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test('unsupported source label kind is rejected', () {
    expect(
      () => TripPlace.fromJson(const {
        'point': {'latitude': 50, 'longitude': 30},
        'selection': 'map',
        'label_kind': 'precise_guessed_address',
      }),
      throwsFormatException,
    );
  });
}
