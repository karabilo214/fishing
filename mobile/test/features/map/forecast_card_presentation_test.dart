import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/hydrology/domain/surface_temperature.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/waterbody_card.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

SurfaceTemperature fixtureEstimate({double value = 290.15}) =>
    SurfaceTemperature.fromJson({
      'schema': 'surface-temperature/v1',
      'layer': 'surface_mixed',
      'method': 'modelled',
      'experimental': true,
      'date': '2025-07-01',
      'model_version': 'fixture/v1',
      'temperature_k': value,
      'range_k': {
        'lower': value - 3,
        'upper': value == 313.15 ? value : value + 3,
      },
      'reason': null,
    }, DateTime.utc(2025, 7, 1, 12));

void main() {
  for (final locale in AppLocalizations.supportedLocales) {
    for (final measured in [false, true]) {
      testWidgets(
        '${locale.languageCode} concise water temperature measured=$measured',
        (tester) async {
          tester.view.physicalSize = const Size(320, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final semantics = tester.ensureSemantics();
          final db = AppDatabase(NativeDatabase.memory());
          final estimate = fixtureEstimate();
          final original = jsonEncode(estimate.json);
          final container = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              activityClockProvider.overrideWith(
                (ref) => Stream.value(estimate.fetchedAt),
              ),
              surfaceTemperatureProvider.overrideWith(
                (ref, id) => Stream.value(estimate),
              ),
              hybridBundleProvider.overrideWith(
                (ref) => Completer<HybridBundle>().future,
              ),
            ],
          );
          var opened = 0;
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: AppTheme.light(),
                locale: locale,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: child!,
                ),
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: Builder(
                      builder: (context) => WaterbodyCard(
                        summary: const WaterbodySummary(
                          id: '11111111-1111-4111-8111-111111111111',
                          name: 'Fixture',
                          distanceM: null,
                        ),
                        depths: WaterbodyDepths.fromJson({
                          'mode': 'C',
                          'zones': {
                            'type': 'FeatureCollection',
                            'features': <Object?>[],
                          },
                        }),
                        waterTemperatureK: measured ? 293.15 : null,
                        favorite: false,
                        onToggleFavorite: () {},
                        onOpenDetails: () => opened++,
                        onClose: () {},
                        format: MeasurementFormatter(
                          units: const DisplayUnits(),
                          l10n: AppLocalizations.of(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          try {
            await tester.pumpAndSettle();
            final l = await AppLocalizations.delegate.load(locale);
            final format = MeasurementFormatter(
              units: const DisplayUnits(),
              l10n: l,
            );
            final expected = measured
                ? format.temperature(293.15)
                : '≈ ${format.temperature(290.15)}';
            expect(find.text(expected), findsOneWidget);
            expect(find.textContaining('t ='), findsNothing);
            expect(find.text(l.surfaceTemperatureEstimateNote), findsNothing);
            expect(find.textContaining('NASA POWER'), findsNothing);
            final open = find.byKey(const ValueKey('open-waterbody-details'));
            expect(
              find.descendant(of: open, matching: find.byType(IconButton)),
              findsOneWidget,
            );
            expect(find.text(l.waterbodyOpenDetails), findsNothing);
            expect(find.byTooltip(l.waterbodyOpenDetails), findsOneWidget);
            expect(
              tester.getSemantics(open).getSemanticsData().label,
              contains(l.waterbodyOpenDetails),
            );
            expect(
              tester.getCenter(open).dy,
              closeTo(tester.getCenter(find.byTooltip(l.favoriteAdd)).dy, 1),
            );
            await tester.tap(open);
            expect(opened, 1);
            expect(estimate.temperatureK, 290.15);
            expect(estimate.lowerK, 287.15);
            expect(estimate.upperK, 293.15);
            expect(estimate.sourceCredits, 'NASA POWER · SYKE');
            expect(jsonEncode(estimate.json), original);
            expect(tester.takeException(), isNull);
          } finally {
            await tester.pumpWidget(const SizedBox());
            container.dispose();
            semantics.dispose();
            await db.close();
          }
        },
      );
    }
  }

  testWidgets(
    'surface-only extrapolation notice removed without changing assessment',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final estimate = fixtureEstimate(value: 313.15);
      final bundle = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
      );
      final facts = currentActivityFacts(
        estimate.fetchedAt,
        latitude: 61,
        longitude: 25,
        waterTemperatureK: 313.15,
        environment: {'water_temperature_layer': 'surface_mixed'},
      );
      final before = bundle
          .modelFor('Esox lucius')!
          .assess(estimate.fetchedAt, facts);
      expect(before.thermalScope, 'surface_only');
      expect(before.extrapolationFactor, lessThan(1));
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          favoritesOwnerProvider.overrideWithValue(null),
          activityClockProvider.overrideWith(
            (ref) => Stream.value(estimate.fetchedAt),
          ),
          surfaceTemperatureProvider.overrideWith(
            (ref, id) => Stream.value(estimate),
          ),
          activityWeatherProvider.overrideWith((ref, id) => Stream.value(null)),
          hybridBundleProvider.overrideWith((ref) async => bundle),
          waterbodyFishProvider.overrideWith(
            (ref, id) => Stream.value(
              WaterbodyFishFacts(
                species: const [LocalFish('Esox lucius')],
                status: 'observed',
                at: estimate.fetchedAt,
              ),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SingleChildScrollView(
                child: HybridForecastPanel(
                  waterbodyId: '11111111-1111-4111-8111-111111111111',
                  latitude: 61,
                  astronomyLongitude: 25,
                ),
              ),
            ),
          ),
        ),
      );
      try {
        await tester.pumpAndSettle();
        final l = await AppLocalizations.delegate.load(const Locale('en'));
        expect(find.text(l.activitySurfaceLayerNote), findsNothing);
        final after = bundle
            .modelFor('Esox lucius')!
            .assess(estimate.fetchedAt, facts);
        expect(after.index, before.index);
        expect(after.extrapolationFactor, before.extrapolationFactor);
        expect(after.scores, before.scores);
      } finally {
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        await db.close();
      }
    },
  );
}
