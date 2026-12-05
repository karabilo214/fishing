import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/presentation/bite_index_label.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/waterbody_card.dart';
import 'package:fishtactix/features/relief/presentation/relief_map_control.dart';
import 'package:fishtactix/features/relief/presentation/relief_map_layer.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import '../test/core/network/fake_adapter.dart';
import '../test/features/relief/relief_fixtures.dart';

const _body = 'abcdef00-0000-4000-8000-000000000001';
const _dataset = 'syke-depth-areas';

Future<void> _until(WidgetTester tester, Future<bool> Function() ready) async {
  for (var i = 0; i < 100; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    if (await tester.runAsync(ready) == true) return;
  }
  fail('Native relief state did not finish loading');
}

Widget _app(Widget home, ProviderContainer container) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        builder: (context, child) => SafeArea(child: child!),
        theme: AppTheme.dark(),
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: home,
      ),
    );

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'native relief contours toggle and survive a style reload from SQLite',
    (tester) async {
      final db = AppDatabase();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(
            ApiClient(Dio()..httpClientAdapter = FakeAdapter()),
          ),
        ],
      );
      ReliefMapLayer? layer;
      MapLibreMapController? map;
      var epoch = 0;
      await tester.runAsync(() async {
        final data = reliefResponse(_body, _dataset);
        final artifact = data['artifact']! as Map<String, Object?>;
        artifact['schema_version'] = 'measured-relief-artifact/v2';
        artifact['topology_version'] = 'measured-relief-topology/v2';
        final collection =
            artifact['feature_collection']! as Map<String, Object?>;
        final features = collection['features']! as List<Object?>;
        final provenance =
            ((features.first! as Map<String, Object?>)['properties']!
                as Map<String, Object?>)['provenance'];
        features.add({
          'type': 'Feature',
          'id': 'd' * 64,
          'geometry': {
            'type': 'MultiPolygon',
            'coordinates': [
              [
                [
                  [24, 61],
                  [24.01, 61],
                  [24.01, 61.01],
                  [24, 61.01],
                  [24, 61],
                ],
                [
                  [24.002, 61.002],
                  [24.002, 61.004],
                  [24.004, 61.004],
                  [24.004, 61.002],
                  [24.002, 61.002],
                ],
              ],
            ],
          },
          'properties': {
            'kind': 'local_deeper_class_candidate',
            'basis': 'interval_class_order',
            'minimum_relief_m': 0,
            'zone': 'source:center',
            'depth_interval': {
              'id': 'source:center',
              'depth_min_m': 2,
              'depth_max_m': 4,
            },
            'provenance': provenance,
          },
        });
        final payload = jsonEncode(data);
        await db
            .into(db.reliefSnapshotCaches)
            .insertOnConflictUpdate(
              ReliefSnapshotCachesCompanion.insert(
                waterbodyId: _body,
                datasetId: _dataset,
                scopeKey: const Value('waterbody'),
                payload: payload,
                payloadSha256: sha256.convert(utf8.encode(payload)).toString(),
                checkedAt: DateTime.now().toUtc(),
              ),
            );
      });
      addTearDown(() async {
        layer?.dispose();
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        container.dispose();
        await tester.runAsync(() async {
          await (db.delete(
            db.reliefSnapshotCaches,
          )..where((r) => r.waterbodyId.equals(_body))).go();
          await db.close();
        });
      });
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Stack(
                children: [
                  MapLibreMap(
                    styleString: Basemap.fallback.styleUrl,
                    initialCameraPosition: const CameraPosition(
                      target: LatLng(61.005, 24.005),
                      zoom: 13,
                    ),
                    onMapCreated: (controller) {
                      map = controller;
                      layer = ReliefMapLayer(MapLibreReliefSurface(controller));
                    },
                    onStyleLoadedCallback: () {
                      layer?.invalidate();
                      setState(() => epoch++);
                    },
                  ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: SizedBox(
                      width: 240,
                      child: ReliefMapControl(
                        body: _body,
                        sources: const {_dataset: 'Измеренный источник'},
                        styleEpoch: epoch,
                        onChanged: (view) async {
                          if (epoch > 0) {
                            await layer?.update(
                              view,
                              ReliefMapStyle.fromTheme(Theme.of(context)),
                            );
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          container,
        ),
      );
      await _until(tester, () async => epoch > 0);
      await tester.tap(find.byType(FilterChip));
      await _until(
        tester,
        () async => (await map!.getLayerIds()).contains(
          MapLibreReliefSurface.layerIds.last,
        ),
      );
      expect(
        await tester.runAsync(() => map!.getSourceIds()),
        contains(MapLibreReliefSurface.sourceId),
      );
      final mapSize = tester.getSize(find.byType(MapLibreMap));
      await _until(
        tester,
        () async =>
            (await map!.queryRenderedFeaturesInRect(
              Rect.fromLTWH(0, 0, mapSize.width, mapSize.height),
              MapLibreReliefSurface.layerIds,
              null,
            )).length >=
            2,
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump();
      if (const bool.fromEnvironment('RELIEF_VISUAL_HOLD')) {
        debugPrint('RELIEF_MAP_NATIVE_READY');
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 20)),
        );
      }
      await tester.runAsync(() => map!.setStyle(Basemap.fallback.styleUrl));
      await _until(
        tester,
        () async =>
            epoch > 1 &&
            (await map!.getLayerIds()).contains(
              MapLibreReliefSurface.layerIds.last,
            ),
      );
      await tester.tap(find.byType(FilterChip));
      await _until(
        tester,
        () async => !(await map!.getSourceIds()).contains(
          MapLibreReliefSurface.sourceId,
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'native freezing state and readable species score remain visible offline',
    (tester) async {
      final db = AppDatabase();
      final now = DateTime.now().toUtc();
      await tester.runAsync(() async {
        final data = {
          'schema': 'surface-temperature/v1',
          'date': now.toIso8601String().substring(0, 10),
          'layer': 'surface_mixed',
          'method': 'modelled',
          'experimental': true,
          'model_version': 'native-fixture',
          'temperature_k': null,
          'range_k': null,
          'reason': 'outside_open_water_domain',
          'freezing_possible': true,
        };
        await db
            .into(db.syncState)
            .insertOnConflictUpdate(
              SyncStateCompanion.insert(
                key: 'surface-temperature/$_body',
                value: jsonEncode({
                  'data': data,
                  'fetched_at': now.toIso8601String(),
                }),
              ),
            );
      });
      final bundle = await tester.runAsync(
        () async => HybridBundle.runtime(
          await rootBundle.loadString('assets/models/activity_runtime.json'),
        ),
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(
            ApiClient(Dio()..httpClientAdapter = FakeAdapter()),
          ),
          favoritesOwnerProvider.overrideWithValue('guest'),
          activityClockProvider.overrideWith((ref) => Stream.value(now)),
          hybridBundleProvider.overrideWith((ref) async => bundle!),
          waterbodyFishProvider.overrideWith(
            (ref, id) => Stream.value(
              WaterbodyFishFacts(species: const [], status: 'unknown', at: now),
            ),
          ),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        container.dispose();
        await tester.runAsync(() async {
          await (db.delete(
            db.syncState,
          )..where((r) => r.key.equals('surface-temperature/$_body'))).go();
          await db.close();
        });
      });
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    const ActivitySpeciesRow(label: 'Щука', index: 85),
                    WaterbodyCard(
                      summary: const WaterbodySummary(
                        id: _body,
                        name: 'Контрольный водоём',
                        distanceM: 0,
                      ),
                      depths: const WaterbodyDepths(
                        mode: DepthMode.none,
                        meanDepthM: null,
                        meanDepthModelled: false,
                        deepestMinM: null,
                        deepestMaxM: null,
                        attributions: [],
                        zones: {
                          'type': 'FeatureCollection',
                          'features': <Object?>[],
                        },
                      ),
                      format: MeasurementFormatter(
                        units: const DisplayUnits(),
                        l10n: AppLocalizations.of(context),
                      ),
                      onClose: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
          container,
        ),
      );
      await _until(
        tester,
        () async => find.text('Возможен лёд').evaluate().isNotEmpty,
      );
      expect(find.byIcon(Icons.ac_unit), findsOneWidget);
      if (const bool.fromEnvironment('RELIEF_VISUAL_HOLD')) {
        debugPrint('FREEZING_NATIVE_READY');
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 20)),
        );
      }
      expect(
        find.descendant(
          of: find.byType(ActivitySpeciesRow),
          matching: find.text('85'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
