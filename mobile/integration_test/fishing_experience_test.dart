import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/domain/activity_solar_phase.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_engine.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Controlled native UI scenario; it is not fishing or training evidence.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native expert index and saved rule provenance work offline', (
    tester,
  ) async {
    final db = AppDatabase();
    final id = 'experience-test-${const Uuid().v4()}';
    addTearDown(() async {
      await (db.delete(
        db.activityChecks,
      )..where((r) => r.waterbodyId.equals(id))).go();
      await db.close();
    });
    final bundle = await tester.runAsync(
      () async => HybridBundle(
        await rootBundle.loadString('assets/models/hybrid_activity.json'),
        experience: FishingExperienceEngine(
          await rootBundle.loadString('assets/models/fishing_experience.json'),
        ),
      ),
    );
    final now = [
      for (var minute = 0; minute < 1440; minute++)
        DateTime.utc(2026, 7).add(Duration(minutes: minute)),
    ].firstWhere((at) => activitySolarPhase(at, 50, 30) == 'dawn');
    await tester.runAsync(() => db.customSelect('SELECT 1').get());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          favoritesOwnerProvider.overrideWithValue('guest'),
          hybridBundleProvider.overrideWith((ref) async => bundle!),
          activityClockProvider.overrideWith((ref) => Stream.value(now)),
          activityWeatherProvider.overrideWith((ref, id) => Stream.value(null)),
          surfaceTemperatureProvider.overrideWith(
            (ref, id) => Stream.value(null),
          ),
          sectionSurfaceTemperatureProvider.overrideWith(
            (ref, point) => Stream.value(null),
          ),
          waterbodyFishProvider.overrideWith(
            (ref, id) => Stream.value(
              WaterbodyFishFacts(
                species: const [LocalFish('Tinca tinca')],
                status: 'observed',
                at: now,
              ),
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HybridForecastPanel(
                waterbodyId: id,
                latitude: 50,
                longitude: 30,
                waterTemperatureK: 295.15,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Fishing Experience Engine · experimental'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('My saved forecasts'));
    await tester.tap(find.text('My saved forecasts'));
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('save-current-forecast'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    final row = await tester.runAsync(
      () => (db.select(
        db.activityChecks,
      )..where((r) => r.waterbodyId.equals(id))).getSingle(),
    );
    final saved = jsonDecode(row!.prediction) as Map<String, Object?>;
    final trace = saved['fishing_experience']! as Map<String, Object?>;
    expect(trace['experimental'], true);
    expect(trace['base_validation_applies_to_adjusted_index'], false);
    expect(trace['version'], bundle!.experience!.version);
    expect(saved['index'], inInclusiveRange(10, 85));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });
}
