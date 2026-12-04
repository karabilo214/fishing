import 'dart:convert';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/catches/data/catch_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_screen.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_session_entry.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/species/data/species_repository.dart';
import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/wait_for_widget.dart';

import '../species/species_fixture.dart';

final fixtureAccessProvider =
    NotifierProvider<FixtureAccess, MediaOwnerContext>(FixtureAccess.new);

class FixtureAccess extends Notifier<MediaOwnerContext> {
  @override
  MediaOwnerContext build() => const MediaOwnerContext(
    ownerId: guestUserId,
    sessionEpoch: 1,
    cloudAllowed: false,
  );
  void reenter() {
    state = MediaOwnerContext(
      ownerId: state.ownerId,
      sessionEpoch: state.sessionEpoch + 1,
      cloudAllowed: state.cloudAllowed,
    );
  }
}

class OfflineLocation implements LocationService {
  @override
  Future<LocationAccess> access() async => LocationAccess.deniedForever;
  @override
  Future<GridPoint?> current() async => null;
  @override
  Future<void> openLocationSettings() async {}
  @override
  Future<void> openSettings() async {}
  @override
  Future<LocationAccess> request() async => LocationAccess.deniedForever;
}

class FishingFixture {
  final db = AppDatabase(NativeDatabase.memory());
  String owner = guestUserId;
  int epoch = 1;
  DateTime now = DateTime.utc(2026, 12, 3, 12);
  late final repository = FishingSessionRepository(
    db,
    isOwner: (value) => value == owner,
    epoch: () => epoch,
    clock: () => now,
  );
  Future<void> prepare() async {
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    final sample = <String, Object?>{
      'time': '2026-12-03T12:00:00Z',
      'air_temperature_k': 285.15,
      'sea_level_pressure_pa': 101325,
      'wind_speed_m_s': 3,
      'wind_gust_m_s': 5,
      'wind_direction_deg': 180,
      'relative_humidity': 0.5,
      'symbol': 'cloudy',
      'precipitation_next_hour_m': 0,
    };
    await db
        .into(db.weatherSnapshots)
        .insert(
          WeatherSnapshotsCompanion.insert(
            kind: 'forecast',
            latitude: 50,
            longitude: 20,
            payload: jsonEncode({
              'provider': {
                'id': 'synthetic',
                'attribution': 'Synthetic forecast source',
              },
              'updated_at': '2026-12-03T11:30:00Z',
              'current': sample,
              'hours': [
                sample,
                {...sample, 'time': '2026-12-03T13:00:00Z'},
              ],
            }),
            fetchedAt: now.subtract(const Duration(minutes: 30)),
          ),
        );
    await db
        .into(db.weatherSnapshots)
        .insert(
          WeatherSnapshotsCompanion.insert(
            kind: 'astronomy',
            latitude: 50,
            longitude: 20,
            payload: jsonEncode({
              'date': '2026-12-03',
              'sunrise': null,
              'sunset': null,
              'moon_phase': 'full_moon',
              'moon_illuminated_fraction': 0.9,
              'method': 'Synthetic calendar method',
            }),
            fetchedAt: now.subtract(const Duration(minutes: 20)),
          ),
        );
  }

  Future<void> close() async {
    repository.dispose();
    await db.close();
  }
}

Future<ProviderContainer> mountFishing(
  WidgetTester tester,
  FishingFixture fixture, {
  FishingStartInput? input,
  Widget? child,
  double textScale = 1,
  SpeciesCatalogEntry? speciesEntry,
  LocationService? location,
  CatchRepository? catches,
}) async {
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(fixture.db),
      if (catches != null) catchRepositoryProvider.overrideWithValue(catches),
      mediaOwnerContextProvider.overrideWith(
        (ref) => ref.watch(fixtureAccessProvider),
      ),
      speciesDetailsProvider.overrideWith(
        (ref, id) => Stream.value(speciesEntry),
      ),
      fishingSessionRepositoryProvider.overrideWithValue(fixture.repository),
      locationServiceProvider.overrideWithValue(location ?? OfflineLocation()),
      displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: child ?? FishingScreen(initialInput: input),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> unmountFishing(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await tester.pumpWidget(const SizedBox());
  container.dispose();
  await tester.pumpAndSettle();
}

Future<void> revealFishing(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; finder.evaluate().isEmpty && attempt < 50; attempt++) {
    final state = tester.state<ScrollableState>(find.byType(Scrollable).first);
    final position = state.position;
    position.jumpTo((position.pixels + 200).clamp(0, position.maxScrollExtent));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> tapFishing(WidgetTester tester, Finder finder) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await revealFishing(tester, finder);
  await waitForWidget(tester, finder.hitTestable());
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void fishingSessionWidgetTests() {
  late FishingFixture fixture;
  setUp(() async {
    fixture = FishingFixture();
    await fixture.prepare();
  });
  tearDown(() async => await fixture.close());
  testWidgets('More help stays in related information popups', (tester) async {
    final container = await mountFishing(
      tester,
      fixture,
      child: const FishingScreen(detailsMode: true),
    );
    final l = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l.fishingStageGridNotice), findsNothing);
    expect(find.text(l.fishingOfflineNotice), findsNothing);
    expect(find.byKey(const ValueKey('fishing-grid-help')), findsNothing);
    await tapFishing(tester, find.byKey(const ValueKey('fishing-start-help')));
    expect(find.text(l.fishingOfflineNotice), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await unmountFishing(tester, container);
  });
  testWidgets(
    'guest manual place starts offline and keeps unknown context honest',
    (tester) async {
      final container = await mountFishing(tester, fixture);
      await tester.enterText(
        find.byKey(const ValueKey('fishing-place')),
        'Quiet bank',
      );
      await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
      await waitForWidget(tester, find.text('Fishing in progress'));
      expect(find.text('Fishing in progress'), findsWidgets);
      expect(find.text('Waterbody unknown'), findsNothing);
      expect(
        find.byKey(const ValueKey('fishing-snapshot-weather')),
        findsNothing,
      );
      final rows = await tester.runAsync(
        () => fixture.repository.watchAll(guestUserId).first,
      );
      expect(rows, hasLength(1));
      expect(rows!.single.input.placeName, 'Quiet bank');
      expect(
        rows.single.initialSnapshot.sections['weather']!.status,
        'no_data',
      );
      await unmountFishing(tester, container);
    },
  );
  testWidgets(
    'snapshot survives reopen and complete without catch or AI claims',
    (tester) async {
      var container = await mountFishing(
        tester,
        fixture,
        input: FishingStartInput(
          placeName: 'Synthetic shore',
          point: const GridPoint(50, 20),
        ),
      );
      await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-snapshot-weather')),
      );
      expect(find.text('Synthetic forecast source'), findsNothing);
      expect(find.text('Temperature: 12\u00a0°C'), findsOneWidget);
      expect(find.text('Wind: 3\u00a0m/s'), findsOneWidget);
      expect(find.text('Humidity: 50%'), findsOneWidget);
      expect(
        find.text('Forecast data, not a measurement at your fishing spot.'),
        findsNothing,
      );
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-snapshot-weather-help')),
      );
      expect(
        find.text('Forecast data, not a measurement at your fishing spot.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tapFishing(
        tester,
        find.byKey(const ValueKey('fishing-snapshot-moon')),
      );
      expect(find.textContaining('Source calendar date:'), findsOneWidget);
      expect(find.text('90% illuminated'), findsOneWidget);
      final first = (await tester.runAsync(
        () => fixture.repository.watchActive(guestUserId).first,
      ))!;
      final original = jsonEncode(first.initialSnapshot.toJson());
      await unmountFishing(tester, container);
      fixture.now = fixture.now.add(const Duration(seconds: 90));
      container = await mountFishing(
        tester,
        fixture,
        input: FishingStartInput(placeName: 'Different attempted place'),
      );
      expect(find.text('Synthetic shore'), findsWidgets);
      expect(find.byKey(const ValueKey('fishing-start')), findsNothing);
      await tapFishing(tester, find.byKey(const ValueKey('fishing-complete')));
      await tester.tap(
        find.widgetWithText(FilledButton, 'Finish locally').last,
      );
      await tester.pumpAndSettle();
      expect(find.text('Session summary').hitTestable(), findsOneWidget);
      final completed = (await tester.runAsync(
        () => fixture.repository.watchById(guestUserId, first.id).first,
      ))!;
      expect(completed.status, 'completed');
      expect(completed.durationSeconds, 90);
      expect(jsonEncode(completed.initialSnapshot.toJson()), original);
      expect(
        await tester.runAsync(
          () => fixture.repository.watchActive(guestUserId).first,
        ),
        isNull,
      );
      expect(find.text('Duration: 0 h 1 min 30 s'), findsOneWidget);
      await unmountFishing(tester, container);
    },
  );
  testWidgets('denied location does not block a manual offline start', (
    tester,
  ) async {
    final container = await mountFishing(tester, fixture);
    await tapFishing(tester, find.text('Use approximate device location'));
    expect(
      find.text('Location is unavailable. You can start with a place name.'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('fishing-place')),
      'Manual place',
    );
    await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
    await waitForWidget(tester, find.text('Fishing in progress'));
    expect(find.text('Fishing in progress'), findsWidgets);
    await unmountFishing(tester, container);
  });
  testWidgets('entry repeats resume the same current-owner record', (
    tester,
  ) async {
    final input = FishingStartInput(
      placeName: 'Entry shore',
      point: const GridPoint(50, 20),
    );
    final container = await mountFishing(
      tester,
      fixture,
      child: Scaffold(
        body: Center(child: FishingSessionEntry(initialInput: input)),
      ),
    );
    await tapFishing(tester, find.byKey(const ValueKey('fishing-entry')));
    await tapFishing(tester, find.byKey(const ValueKey('fishing-place-more')));
    await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
    Navigator.of(tester.element(find.byType(FishingScreen))).pop();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Go to fishing'), findsOneWidget);
    await tapFishing(tester, find.byKey(const ValueKey('fishing-entry')));
    await tapFishing(tester, find.byKey(const ValueKey('fishing-place-more')));
    expect(find.byKey(const ValueKey('fishing-start')), findsNothing);
    expect(find.text('Entry shore'), findsWidgets);
    final rows = await tester.runAsync(
      () => fixture.repository.watchAll(guestUserId).first,
    );
    expect(rows, hasLength(1));
    await unmountFishing(tester, container);
  });
  testWidgets(
    'same-owner epoch change hides private session and blocks old completion',
    (tester) async {
      final container = await mountFishing(
        tester,
        fixture,
        input: FishingStartInput(placeName: 'Private old place'),
      );
      await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
      await tapFishing(tester, find.byKey(const ValueKey('fishing-complete')));
      fixture.epoch = 2;
      container.read(fixtureAccessProvider.notifier).reenter();
      await tester.pumpAndSettle();
      expect(find.text('Private old place'), findsNothing);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Finish locally').last,
      );
      await tester.pumpAndSettle();
      final active = await tester.runAsync(
        () => fixture.repository.watchActive(guestUserId).first,
      );
      expect(active, isNotNull);
      expect(active!.endedAt, isNull);
      await unmountFishing(tester, container);
    },
  );
  testWidgets('narrow large text form remains scrollable without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = await mountFishing(tester, fixture, textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('fishing-place')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('fishing-place')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('fishing-place')),
      'Narrow shore',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tapFishing(tester, find.byKey(const ValueKey('fishing-start')));
    expect(
      await tester.runAsync(
        () => fixture.repository.watchActive(guestUserId).first,
      ),
      isNotNull,
    );
    expect(tester.takeException(), isNull);
    await unmountFishing(tester, container);
  });
  testWidgets(
    'target uses cached local variants only for matching selected version',
    (tester) async {
      final data = speciesFixture(local: null);
      (data['aliases']! as List<Object?>).add({
        'language': 'en',
        'name': 'Example fish',
        'source_ids': ['col:317005:TEST1'],
      });
      final metadata = SpeciesCatalogMetadata(speciesMetadata([data]));
      final entry = SpeciesCatalogEntry(
        SpeciesTaxon(data),
        metadata,
        fixture.now,
      );
      final selection = SpeciesSelection(
        speciesId: data['id']! as String,
        scientificName: data['scientific_name']! as String,
        catalogVersion: metadata.version,
      );
      var container = await mountFishing(
        tester,
        fixture,
        input: FishingStartInput(
          placeName: 'Target place',
          targetSpecies: selection,
        ),
        speciesEntry: entry,
      );
      expect(find.text('Example fish\nPerca exemplaris'), findsOneWidget);
      await unmountFishing(tester, container);
      container = await mountFishing(
        tester,
        fixture,
        input: FishingStartInput(
          placeName: 'Target place',
          targetSpecies: SpeciesSelection(
            speciesId: selection.speciesId,
            scientificName: selection.scientificName,
            catalogVersion: 'f' * 64,
          ),
        ),
        speciesEntry: entry,
      );
      expect(find.text('Example fish\nPerca exemplaris'), findsNothing);
      expect(find.text('Perca exemplaris'), findsOneWidget);
      await unmountFishing(tester, container);
    },
  );
}

void main() => fishingSessionWidgetTests();
