import 'dart:io';

import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/hydrology/domain/surface_temperature.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/waterbody_card.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final now = DateTime.utc(2026, 12, 4, 12);
  Map<String, Object?> data(bool freezing) => {
    'schema': 'surface-temperature/v1',
    'layer': 'surface_mixed',
    'method': 'modelled',
    'experimental': true,
    'date': '2026-12-04',
    'model_version': 'fixture',
    'temperature_k': null,
    'range_k': null,
    'reason': 'outside_open_water_domain',
    'freezing_possible': freezing,
  };
  Widget app({
    required bool freezing,
    double? measured,
    String locale = 'en',
    bool expanded = false,
    bool river = false,
  }) => ProviderScope(
    overrides: [
      favoritesOwnerProvider.overrideWithValue(null),
      activityClockProvider.overrideWith((ref) => Stream.value(now)),
      hybridBundleProvider.overrideWith(
        (ref) async => HybridBundle(
          File('assets/models/hybrid_activity.json').readAsStringSync(),
        ),
      ),
      surfaceTemperatureProvider.overrideWith(
        (ref, id) =>
            Stream.value(SurfaceTemperature.fromJson(data(freezing), now)),
      ),
      sectionSurfaceTemperatureProvider.overrideWith(
        (ref, point) =>
            Stream.value(SurfaceTemperature.fromJson(data(freezing), now)),
      ),
      waterbodyFishProvider.overrideWith(
        (ref, id) => Stream.value(
          WaterbodyFishFacts(species: const [], status: 'unknown', at: now),
        ),
      ),
    ],
    child: MaterialApp(
      locale: Locale(locale),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Builder(
        builder: (context) => Scaffold(
          body: SingleChildScrollView(
            child: WaterbodyCard(
              summary: const WaterbodySummary(
                id: '11111111-1111-4111-8111-111111111111',
                name: 'Lake',
                distanceM: 0,
              ),
              depths: const WaterbodyDepths(
                mode: DepthMode.none,
                meanDepthM: null,
                meanDepthModelled: false,
                deepestMinM: null,
                deepestMaxM: null,
                attributions: [],
                zones: {'type': 'FeatureCollection', 'features': <Object?>[]},
              ),
              format: MeasurementFormatter(
                units: const DisplayUnits(),
                l10n: AppLocalizations.of(context),
              ),
              waterTemperatureK: measured,
              expanded: expanded,
              section: river ? (latitude: 47.9, longitude: 33.3) : null,
              onClose: () {},
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'the temperature block remains visible when no value is available',
    (tester) async {
      await tester.pumpWidget(app(freezing: false));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Surface water temperature'), findsOneWidget);
    },
  );
  testWidgets(
    'a freezing signal shows a snowflake and an explicitly uncertain label',
    (tester) async {
      await tester.pumpWidget(app(freezing: true));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.ac_unit), findsOneWidget);
      expect(find.text('Ice possible'), findsOneWidget);
    },
  );
  testWidgets(
    'an actual water measurement takes priority over a model freezing signal',
    (tester) async {
      await tester.pumpWidget(app(freezing: true, measured: 278.15));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.ac_unit), findsNothing);
      expect(find.textContaining('5\u00a0°C'), findsOneWidget);
    },
  );
  testWidgets(
    'a reported subzero measurement keeps its number and gains a snowflake',
    (tester) async {
      await tester.pumpWidget(app(freezing: false, measured: 272.15));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.ac_unit), findsOneWidget);
      expect(find.textContaining('°C'), findsOneWidget);
    },
  );
  for (final entry in {
    'en': 'Ice possible',
    'ru': 'Возможен лёд',
    'uk': 'Можливий лід',
    'de': 'Eis möglich',
  }.entries) {
    testWidgets('${entry.key} river details show possible ice at phone width', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        app(freezing: true, locale: entry.key, river: true, expanded: true),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.ac_unit), findsOneWidget);
      expect(find.text(entry.value), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  test('freezing signals expire and never become numerical index input', () {
    final estimate = SurfaceTemperature.fromJson(data(true), now);
    expect(estimate.valueAt(now), isNull);
    expect(estimate.freezingPossibleAt(now), true);
    expect(
      estimate.freezingPossibleAt(now.add(const Duration(days: 1))),
      false,
    );
    expect(
      SurfaceTemperature.fromJson(
        data(true),
        now.add(const Duration(minutes: 10)),
      ).freezingPossibleAt(now),
      false,
    );
  });
  test(
    'rejects contradictory freezing flags and preserves old unknown responses',
    () {
      final old = data(false)..remove('freezing_possible');
      expect(
        SurfaceTemperature.fromJson(old, now).freezingPossibleAt(now),
        false,
      );
      for (final invalid in [
        {...data(true), 'freezing_possible': 'yes'},
        {...data(true), 'freezing_possible': null},
        {...data(true), 'reason': 'missing_forcing'},
        {...data(true), 'temperature_k': 290.15},
      ]) {
        expect(
          () => SurfaceTemperature.fromJson(invalid, now),
          throwsFormatException,
        );
      }
    },
  );
}
