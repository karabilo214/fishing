import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/features/trips/presentation/trip_route_map.dart';
import 'package:fishtactix/features/trips/presentation/trip_route_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/core/network/fake_adapter.dart';
import '../test/features/trips/trip_route_test.dart' as fixture;

/// Synthetic native scenario. The host executes this with --no-uninstall.
/// No real tile, source, account or AI endpoint is used.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'route is refreshed explicitly then reopened from private SQLite',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.syncState)
          .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
      final adapter = FakeAdapter()
        ..on(
          'POST',
          '/trips/preview',
          (_) => json(200, {'data': fixture.routePreview(fixture.routeRoad())}),
        );
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          tripOwnerProvider.overrideWithValue('guest'),
          displayUnitsProvider.overrideWithValue(
            const AsyncData(DisplayUnits()),
          ),
          apiClientProvider.overrideWithValue(ApiClient(dio)),
        ],
      );
      addTearDown(container.dispose);
      final plan = TripDraft(
        id: '00000000-0000-4000-8000-000000000001',
        ownerId: 'guest',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        origin: TripPlace(point: TripGeoPoint(50, 30), label: 'A fixture'),
        destination: TripPlace(point: TripGeoPoint(51, 31), label: 'B fixture'),
        plannedTravelSeconds: 86400,
      );
      expect(await container.read(tripsRepositoryProvider).save(plan), isTrue);
      TripRouteMapData? map;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TripRouteScreen(
                        draftId: plan.id,
                        mapBuilder: (_, data) {
                          map = data;
                          return const Center(
                            child: Text('Synthetic map; no tile requests'),
                          );
                        },
                      ),
                    ),
                  ),
                  child: const Text('Open synthetic route'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open synthetic route'));
      await tester.pumpAndSettle();
      expect(adapter.requests, isEmpty);
      expect(map!.geometry, isNull);
      await tester.scrollUntilVisible(
        find.text('Update trip facts'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Update trip facts'));
      await tester.pumpAndSettle();
      expect(adapter.requests.length, 1);
      expect(adapter.requests.single.path, '/trips/preview');
      expect(map!.geometry!.lines.length, 2);
      expect(map!.origin, plan.origin!.point);
      expect(map!.destination, plan.destination!.point);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open synthetic route'));
      await tester.pumpAndSettle();
      expect(adapter.requests.length, 1);
      expect(map!.geometry!.lines.length, 2);
      expect((await db.select(db.tripFactSnapshots).get()).length, 1);
      expect(
        await container
            .read(tripsRepositoryProvider)
            .watch('guest', plan.id)
            .first,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
