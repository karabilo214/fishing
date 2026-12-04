import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_snapshot_builder.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_handler.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_wire.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/home/data/suggestions_repository.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/home/presentation/home_screen.dart';
import 'package:fishtactix/features/map/presentation/map_focus.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/weather/presentation/weather_controller.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'home_screen_ui_test.dart' show HomeUiWeather;

void main() {
  testWidgets('forecast selection binds photo-only fishing before map lookup', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    final input = FishingStartInput(photoContext: true);
    final now = DateTime.utc(2026, 12, 4);
    final initial = await FishingSnapshotBuilder(db)
        .capture('guest', input, now);
    const id = '20000000-0000-4000-8000-000000000001';
    const body = '30000000-0000-4000-8000-000000000001';
    final session = FishingSession(
      id: id,
      ownerId: 'guest',
      version: 1,
      startedAt: now,
      input: input,
      initialSnapshot: initial,
    );
    await installFishingWire(db, 'guest', fishingSessionEntity, id, {
      'session': session.toJson(),
      'completion_evidence': null,
    });
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        mediaOwnerContextProvider.overrideWithValue(
          const MediaOwnerContext(
            ownerId: 'guest',
            sessionEpoch: 1,
            cloudAllowed: false,
          ),
        ),
        weatherControllerProvider.overrideWith(HomeUiWeather.new),
        weatherFactsProvider.overrideWith((ref) => Stream.value(null)),
        displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
        recommendationOwnerProvider.overrideWithValue(null),
        hybridBundleProvider.overrideWith(
          (ref) async => HybridBundle(
            '{"format":"experimental-hybrid-mobile/v1","experimental":true}',
          ),
        ),
        suggestionsProvider.overrideWith(
          (ref) => Stream.value([
            const SuggestedWaterbody(
              id: body,
              name: 'Chosen lake',
              kind: 'lake',
              areaM2: null,
              latitude: 61,
              longitude: 24,
              distanceM: 100,
              favorite: false,
            ),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const HomeScreen()),
        GoRoute(
          path: '/map',
          builder: (_, _) => const Scaffold(body: Text('Selected map')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Chosen lake'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Chosen lake'));
    await tester.pumpAndSettle();
    expect(find.text('Selected map'), findsOneWidget);
    final context = await tester.runAsync(
      () => container
          .read(fishingSpeciesSuggestionsRepositoryProvider)
          .watchContext('guest', id)
          .first,
    );
    expect(context!.waterbodyId, body);
    expect(context.input!.placeName, 'Chosen lake');
    expect(container.read(mapFocusProvider)!.waterbody!.id, body);
    final restored = await tester.runAsync(
      () => container
          .read(fishingSessionRepositoryProvider)
          .watchActive('guest')
          .first,
    );
    expect(restored!.input.waterbodyId, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
