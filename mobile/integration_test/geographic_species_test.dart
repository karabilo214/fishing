import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Real imported Inhulets section and API; no invented catches or fish list.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'real Inhulets inventory reaches offline UI with perch retained',
    (tester) async {
      const id = '0039cd0f-33dc-5629-b29e-199c01dea11f';
      final db = AppDatabase();
      final container = ProviderContainer(
        overrides: [
          appEnvironmentProvider.overrideWithValue(
            AppEnvironment.fromDefines(),
          ),
          appDatabaseProvider.overrideWithValue(db),
          favoritesOwnerProvider.overrideWithValue(null),
          surfaceTemperatureProvider.overrideWith(
            (ref, key) => Stream.value(null),
          ),
          activityWeatherProvider.overrideWith(
            (ref, key) => Stream.value(null),
          ),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        await tester.runAsync(db.close);
      });
      await tester.runAsync(() async {
        await db.customSelect('SELECT 1').get();
        await container
            .read(waterbodyFishRepositoryProvider)
            .refresh(id, force: true);
        await container.read(hybridBundleProvider.future);
      });
      final facts = await tester.runAsync(
        () => container.read(waterbodyFishRepositoryProvider).watch(id).first,
      );
      expect(facts!.geographyScope, 'river_context');
      expect(facts.geographyId, 'ua-inhulets');
      final names = facts.basinSpecies
          .map((fish) => fish.scientificName)
          .toList();
      expect(names, hasLength(30));
      expect(names, contains('Perca fluviatilis'));
      expect(names, isNot(contains('Cottus gobio')));
      expect(names, isNot(contains('Sander volgensis')));
      // UI reads the persisted response after connectivity is removed.
      container.read(apiClientProvider).dio.close(force: true);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.dark(),
            locale: const Locale('ru'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: const Scaffold(
              body: SingleChildScrollView(
                child: HybridForecastPanel(
                  waterbodyId: id,
                  latitude: 48.62831655,
                  longitude: 33.12615883,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final heading = find.text('Виды реки · Інгулець (30)');
      expect(heading, findsOneWidget);
      await tester.ensureVisible(heading);
      await tester.tap(heading);
      await tester.pumpAndSettle();
      expect(find.text('Окунь'), findsAtLeastNWidgets(1));
      expect(find.text('Щука'), findsAtLeastNWidgets(1));
      expect(find.textContaining('Баба-рыба'), findsNothing);
      debugPrint(
        'Inhulets: 30 source-admitted fish cached and shown offline; '
        'perch retained.',
      );
    },
  );
}
