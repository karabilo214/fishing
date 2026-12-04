import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show StringExpressionOperators;
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/map/presentation/map_focus.dart';
import 'package:fishtactix/features/map/presentation/map_screen.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/features/weather/weather_fixtures.dart';

/// Real local API, imported OSM geometry and actual bundled weights.
/// Coordinates are public river locations; the device GPS is never read.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('two real locations of one river keep their own saved point', (
    tester,
  ) async {
    final db = AppDatabase();
    await tester.runAsync(() => db.customSelect('SELECT 1').get());
    await tester.runAsync(
      () => (db.delete(
        db.weatherSnapshots,
      )..where((r) => r.kind.like('river-weather/%'))).go(),
    );
    final bundle = await tester.runAsync(() async {
      final files = await Future.wait([
        rootBundle.loadString('assets/models/hybrid_activity.json'),
        rootBundle.loadString('assets/models/fish_names.json'),
      ]);
      final labels = jsonDecode(files[1]) as Map<String, Object?>;
      return HybridBundle(
        files[0],
        localizedNames: labels['names']! as Map<String, Object?>,
      );
    });
    final container = ProviderContainer(
      overrides: [
        appEnvironmentProvider.overrideWithValue(AppEnvironment.fromDefines()),
        appDatabaseProvider.overrideWithValue(db),
        favoritesOwnerProvider.overrideWithValue('river-section-check'),
        locationServiceProvider.overrideWithValue(FakeLocation()),
        hybridBundleProvider.overrideWith((ref) async => bundle!),
      ],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1));
      container.dispose();
      await tester.runAsync(db.close);
    });
    final weatherPoints = <(double, double)>[];
    container
        .read(apiClientProvider)
        .dio
        .interceptors
        .add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              if (request.path == '/weather/forecast') {
                weatherPoints.add((
                  (request.queryParameters['lat']! as num).toDouble(),
                  (request.queryParameters['lon']! as num).toDouble(),
                ));
              }
              handler.next(request);
            },
          ),
        );
    debugPrint('River check: native storage and bundle ready');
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
          home: const MapScreen(),
        ),
      ),
    );
    debugPrint('River check: map mounted');
    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 500)),
        );
        await tester.pump();
        if (ready()) return;
      }
      fail('River section did not finish loading');
    }

    container.read(mapFocusProvider.notifier).request = const MapFocus(
      64.2239,
      27.7735,
    );
    await until(
      () =>
          weatherPoints.contains((64.22, 27.77)) &&
          find.text('Kajaaninjoki').evaluate().isNotEmpty,
    );
    container.read(mapFocusProvider.notifier).request = const MapFocus(
      64.2243,
      27.7484,
    );
    await until(() => weatherPoints.contains((64.22, 27.75)));
    expect(weatherPoints, containsAll([(64.22, 27.77), (64.22, 27.75)]));
    debugPrint('River check: both weather cells requested');
    final details = find.byKey(const ValueKey('open-waterbody-details'));
    await tester.ensureVisible(details);
    await tester.tap(details);
    await until(
      () => find.text('Мои сохранённые прогнозы').evaluate().isNotEmpty,
    );
    await tester.ensureVisible(find.text('Мои сохранённые прогнозы'));
    await tester.tap(find.text('Мои сохранённые прогнозы'));
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
    final save = find.byKey(const ValueKey('save-current-forecast'));
    await until(() => save.evaluate().isNotEmpty);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
    final rows = (await tester.runAsync(
      () => (db.select(
        db.activityChecks,
      )..where((r) => r.ownerId.equals('river-section-check'))).get(),
    ))!;
    final input = jsonDecode(rows.last.inputs) as Map<String, Object?>;
    final context = input['presence_context']! as Map<String, Object?>;
    final point = context['selected_point']! as Map<String, Object?>;
    expect(point['latitude'], closeTo(64.2243, 1e-9));
    expect(point['longitude'], closeTo(27.7484, 1e-9));
  });
}
