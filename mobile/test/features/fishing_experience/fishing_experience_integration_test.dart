import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/domain/activity_solar_phase.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_engine.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_model.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

HybridBundle bundle({bool experience = true}) => HybridBundle(
  File('assets/models/hybrid_activity.json').readAsStringSync(),
  experience: experience
      ? FishingExperienceEngine(
          File('assets/models/fishing_experience.json').readAsStringSync(),
        )
      : null,
);

DateTime dawn() => [
  for (var minute = 0; minute < 1440; minute++)
    DateTime.utc(2026, 7).add(Duration(minutes: minute)),
].firstWhere((time) => activitySolarPhase(time, 50, 30) == 'dawn');

void main() {
  test('expert layer retains the base thermal and validation trace', () async {
    final enhanced = bundle();
    final plain = bundle(experience: false);
    final at = dawn();
    final facts = currentActivityFacts(
      at,
      latitude: 50,
      longitude: 30,
      waterTemperatureK: 295.15,
    );
    final base = plain.modelFor('Tinca tinca')!.assess(at, facts);
    final result =
        enhanced.modelFor('Tinca tinca')!.assess(at, facts)
            as ExperienceAssessment;
    expect(result.experience['base_index'], base.index);
    expect(result.experience['base_model_version'], plain.version);
    expect(enhanced.version, isNot(plain.version));
    expect(result.scores, base.scores);
    expect(result.extrapolationFactor, base.extrapolationFactor);
    expect(result.thermalScope, base.thermalScope);
    expect(
      result.experience['base_validation_applies_to_adjusted_index'],
      false,
    );
    expect(
      result.experience['neutralized_fields'],
      containsAll(['time_sin', 'time_cos']),
    );
    expect(
      (result.experience['applied']! as List<Object?>)
          .cast<Map<String, Object?>>()
          .any((r) => r['id'] == 'owner:tench_dawn'),
      true,
    );
    expect(result.index, inInclusiveRange(10, 85));
    final invalid = {...facts, 'water_temperature': 400.0};
    expect(enhanced.modelFor('Tinca tinca')!.assess(at, invalid).index, isNull);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await ActivityChecksRepository(db).save(
      owner: 'guest',
      waterbody: 'pond',
      species: 'Tinca tinca',
      version: enhanced.version,
      at: at,
      inputs: facts,
      prediction: result,
    );
    final row = await db.select(db.activityChecks).getSingle();
    final saved = jsonDecode(row.prediction) as Map<String, Object?>;
    expect(saved['fishing_experience'], result.experience);
    expect(saved['index'], result.index);
  });

  testWidgets('labels the adjusted index and saves rule provenance', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() => db.customSelect('SELECT 1').get());
    final at = dawn();
    final model = bundle();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          favoritesOwnerProvider.overrideWithValue('guest'),
          hybridBundleProvider.overrideWith((ref) async => model),
          activityClockProvider.overrideWith((ref) => Stream.value(at)),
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
                at: at,
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HybridForecastPanel(
                waterbodyId: 'pond',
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
    final row = (await tester.runAsync(
      () => db.select(db.activityChecks).getSingle(),
    ))!;
    final saved = jsonDecode(row.prediction) as Map<String, Object?>;
    expect(
      (saved['fishing_experience']! as Map<String, Object?>)['experimental'],
      true,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });
}
