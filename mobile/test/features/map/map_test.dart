import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/waterbody_card.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/fake_adapter.dart';

Map<String, Object?> depthsJson({
  String mode = 'A',
  String? status = 'modelled',
  bool zones = true,
}) => {
  'waterbody_id': 'w1',
  'mode': mode,
  'not_for_navigation': true,
  'mean_depth': status == null
      ? null
      : {'value_m': 17, 'status': status, 'source': 'hydrolakes-v10'},
  'deepest_zone': zones ? {'min_m': 35, 'max_m': 40} : null,
  'datasets': zones
      ? [
          {'id': 'syke-depth-areas', 'attribution': 'Lähde: SYKE'},
        ]
      : <Object?>[],
  'zones': {
    'type': 'FeatureCollection',
    'features': zones
        ? [
            {
              'type': 'Feature',
              'geometry': {'type': 'MultiPolygon', 'coordinates': <Object?>[]},
              'properties': {'depth_min_m': 35, 'depth_max_m': 40},
            },
          ]
        : <Object?>[],
  },
};

void main() {
  group('repository', () {
    late AppDatabase db;
    late FakeAdapter adapter;
    late MapRepository repo;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      adapter = FakeAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter;
      repo = MapRepository(db, ApiClient(dio));
    });

    tearDown(() => db.close());

    test(
      'starts with the built-in base map and keeps the server choice',
      () async {
        expect((await repo.savedBasemap()).id, 'openfreemap-liberty');

        adapter.on(
          'GET',
          '/map/basemaps',
          (_) => json(200, {
            'data': [
              {
                'id': 'own',
                'style_url': 'https://tiles.example/style.json',
                'attribution': '© OpenStreetMap contributors',
                'offline': {'max_tiles': null},
              },
            ],
          }),
        );
        expect((await repo.refreshBasemap()).id, 'own');

        adapter.routes.clear();
        expect(
          (await repo.savedBasemap()).styleUrl,
          'https://tiles.example/style.json',
        );
      },
    );

    test(
      'looks up the waterbody at a tapped point with ~10 m precision',
      () async {
        adapter
          ..on(
            'GET',
            '/waterbodies/nearby',
            (_) => json(200, {
              'data': [
                {'id': 'w1', 'name': null, 'distance_m': 12.5},
              ],
            }),
          )
          ..on(
            'GET',
            '/waterbodies/w1/depths',
            (_) => json(200, {'data': depthsJson()}),
          );

        final found = await repo.waterbodyAt(61.123456, 24.987654);
        expect(found!.id, 'w1');
        expect(found.name, isNull);
        expect(adapter.requests.single.queryParameters, {
          'lat': 61.1235,
          'lon': 24.9877,
          'radius_m': 300,
          'limit': 1,
        });
        final depths = await repo.depths('w1');
        expect(depths.mode, DepthMode.measured);
        expect(depths.hasZones, isTrue);
      },
    );
  });

  group('card', () {
    Future<void> show(WidgetTester tester, WaterbodyDepths depths) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: WaterbodyCard(
              summary: const WaterbodySummary(
                id: 'w1',
                name: null,
                distanceM: 0,
              ),
              depths: depths,
              format: MeasurementFormatter(
                units: const DisplayUnits(),
                l10n: l10n,
              ),
              onClose: () {},
            ),
          ),
        ),
      );
    }

    testWidgets('mode A shows the deepest class as a range and sources', (
      tester,
    ) async {
      await show(tester, WaterbodyDepths.fromJson(depthsJson()));

      expect(find.text('Unnamed waterbody'), findsOneWidget);
      expect(find.text('Measured depths'), findsOneWidget);
      expect(find.text('35 m – 40 m'), findsOneWidget);
      expect(find.text('≈ 17 m (estimate)'), findsOneWidget);
      expect(find.text('Sources: Lähde: SYKE'), findsOneWidget);
      expect(find.text('Not for navigation'), findsOneWidget);
    });

    testWidgets('modes B and C never show a depth map range', (tester) async {
      await show(
        tester,
        WaterbodyDepths.fromJson(
          depthsJson(mode: 'B', status: 'reported', zones: false),
        ),
      );
      expect(find.text('Overall depth only, no depth map'), findsOneWidget);
      expect(find.text('17 m'), findsOneWidget);
      expect(find.text('Deepest zone'), findsNothing);

      await show(
        tester,
        WaterbodyDepths.fromJson(
          depthsJson(mode: 'C', status: null, zones: false),
        ),
      );
      expect(find.text('No measured depths'), findsOneWidget);
      expect(find.text('Average depth'), findsNothing);
      expect(find.text('Not for navigation'), findsOneWidget);
    });
  });
}
