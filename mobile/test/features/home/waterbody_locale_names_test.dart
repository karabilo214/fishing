import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_activity_provider.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/favorites/domain/favorite_waterbody.dart';
import 'package:fishtactix/features/favorites/presentation/favorites_sheet.dart';
import 'package:fishtactix/features/home/data/suggestions_repository.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/home/presentation/home_screen.dart';
import 'package:fishtactix/features/recommendations/data/recommendations_repository.dart';
import 'package:fishtactix/features/weather/presentation/weather_controller.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/fake_adapter.dart';
import '../map/waterbody_names_test.dart' show namedWaterbody;
import 'home_screen_ui_test.dart' show HomeUiWeather;

void main() {
  for (final favorites in [false, true]) {
    testWidgets(
      '${favorites ? 'favorites' : 'home'} follows source names offline',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final db = AppDatabase(NativeDatabase.memory());
        final http = FakeAdapter();
        final waterbody = SuggestedWaterbody.fromJson(namedWaterbody());
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            apiClientProvider.overrideWithValue(
              ApiClient(Dio()..httpClientAdapter = http),
            ),
            weatherControllerProvider.overrideWith(HomeUiWeather.new),
            weatherFactsProvider.overrideWith((ref) => Stream.value(null)),
            suggestionsProvider.overrideWith(
              (ref) => Stream.value([waterbody]),
            ),
            favoritesProvider.overrideWith(
              (ref, owner) => Stream.value([
                FavoriteWaterbody(
                  waterbodyId: waterbody.id,
                  name: waterbody.name,
                  names: waterbody.names,
                  latitude: null,
                  longitude: null,
                  addedAt: DateTime.utc(2026, 12, 3),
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
        var locale = const Locale('ru');
        late StateSetter change;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: StatefulBuilder(
              builder: (context, setState) {
                change = setState;
                return MaterialApp(
                  theme: AppTheme.light(),
                  locale: locale,
                  localizationsDelegates: const [
                    AppLocalizations.delegate,
                    ...GlobalMaterialLocalizations.delegates,
                  ],
                  supportedLocales: AppLocalizations.supportedLocales,
                  home: favorites
                      ? const Scaffold(body: FavoritesSheet(ownerId: 'guest'))
                      : const HomeScreen(),
                );
              },
            ),
          ),
        );
        try {
          for (final entry
              in (namedWaterbody()['names']! as Map<String, Object?>).entries) {
            change(() => locale = Locale(entry.key));
            await tester.pumpAndSettle();
            expect(find.text(entry.value! as String), findsWidgets);
            expect(find.text('Original source name'), findsNothing);
            expect(http.requests, isEmpty);
            expect(tester.takeException(), isNull);
          }
        } finally {
          await tester.pumpWidget(const SizedBox());
          container.dispose();
          await db.close();
        }
      },
    );
  }
}
