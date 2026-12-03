import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_activity_provider.dart';
import 'package:fishtactix/features/home/data/suggestions_repository.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/home/presentation/home_screen.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/weather/presentation/weather_controller.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'home_screen_ui_test.dart' show HomeUiWeather;

void main() {
  for (final area in [0.0, 1.0, 500000.0]) {
    testWidgets('river area $area uses existing display precision', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = AppDatabase(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          weatherControllerProvider.overrideWith(HomeUiWeather.new),
          weatherFactsProvider.overrideWith((ref) => Stream.value(null)),
          suggestionsProvider.overrideWith(
            (ref) => Stream.value([
              SuggestedWaterbody(
                id: 'synthetic-river',
                name: 'Synthetic river',
                kind: 'river',
                areaM2: area,
                latitude: null,
                longitude: null,
                distanceM: 100,
                favorite: false,
              ),
            ]),
          ),
          recommendationOwnerProvider.overrideWithValue(null),
          displayUnitsProvider.overrideWithValue(
            const AsyncData(DisplayUnits()),
          ),
          hybridBundleProvider.overrideWith(
            (ref) async => HybridBundle(
              '{"format":"experimental-hybrid-mobile/v1","experimental":true}',
            ),
          ),
          waterbodyActivityProvider.overrideWith((ref, point) => null),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const HomeScreen(),
          ),
        ),
      );
      try {
        await tester.pumpAndSettle();
        final facts = tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data ?? '')
            .where((text) => text.startsWith('River ·'))
            .single;
        expect(facts, contains('Near you'));
        if (area == 500000) {
          expect(facts, contains('0.5\u00a0km²'));
        } else {
          expect(facts, isNot(contains('km²')));
        }
      } finally {
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        await db.close();
      }
    });
  }
}
