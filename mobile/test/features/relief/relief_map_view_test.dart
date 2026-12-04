import 'dart:convert';

import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/relief/domain/relief_map_view.dart';
import 'package:flutter_test/flutter_test.dart';

import 'relief_fixtures.dart';
import 'relief_survey_fixtures.dart';

void main() {
  test('shows a whole artifact once instead of duplicating its surveys', () {
    final whole = snapshot(reliefResponse(body, dataset));
    final view = ReliefMapView.fromSnapshots(body, dataset, [
      whole,
      snapshot(part(survey('S1'))),
    ]);
    expect(view.collection['features'], hasLength(1));
    expect(view.partial, false);
    expect(view.scoped, false);
    final feature =
        (view.collection['features']! as List<Object?>).single!
            as Map<String, Object?>;
    expect(
      feature['geometry'],
      same(
        (((whole.artifact!['feature_collection']!
                        as Map<String, Object?>)['features']!
                    as List<Object?>)
                .single!
            as Map<String, Object?>)['geometry'],
      ),
    );
    expect(
      (feature['properties']! as Map<String, Object?>)['relief_type'],
      'boundary',
    );
  });

  test('draws only declared surveys and reports missing coverage', () {
    final a = survey('S1');
    final b = survey('S2');
    final rows = [
      snapshot(root([a, b])),
      snapshot(part(a)),
      snapshot(part(survey('unlisted'))),
    ];
    final view = ReliefMapView.fromSnapshots(body, dataset, rows);
    expect(view.collection['features'], hasLength(2));
    expect(view.partial, true);
    expect(view.scoped, true);
    rows.add(snapshot(part(b)));
    final complete = ReliefMapView.fromSnapshots(body, dataset, rows);
    expect(complete.collection['features'], hasLength(4));
    expect(complete.partial, false);
  });

  test('revocation or orphaned survey rows cannot expose saved polygons', () {
    final a = survey('S1');
    expect(
      ReliefMapView.fromSnapshots(body, dataset, [
        snapshot(part(a)),
      ]).hasFeatures,
      false,
    );
    expect(
      ReliefMapView.fromSnapshots(body, dataset, [
        snapshot(reliefResponse(body, dataset, status: 'provider_disabled')),
        snapshot(part(a)),
      ]).hasFeatures,
      false,
    );
  });

  test(
    'preserves candidate polygon holes and keeps class candidates tentative',
    () {
      final data = reliefResponse(body, dataset);
      final artifact = data['artifact']! as Map<String, Object?>;
      artifact['schema_version'] = 'measured-relief-artifact/v2';
      artifact['topology_version'] = 'measured-relief-topology/v2';
      final geometry = {
        'type': 'MultiPolygon',
        'coordinates': [
          [
            [
              [24, 61],
              [24.1, 61],
              [24.1, 61.1],
              [24, 61.1],
              [24, 61],
            ],
            [
              [24.02, 61.02],
              [24.02, 61.03],
              [24.03, 61.03],
              [24.03, 61.02],
              [24.02, 61.02],
            ],
          ],
        ],
      };
      final provenance =
          (((artifact['feature_collection']!
                              as Map<String, Object?>)['features']!
                          as List<Object?>)
                      .single!
                  as Map<String, Object?>)['properties']!
              as Map<String, Object?>;
      final features = [
        for (final (n, kind) in [
          'local_deeper_class_candidate',
          'local_shallower_class_candidate',
        ].indexed)
          {
            'type': 'Feature',
            'id': (n == 0 ? 'c' : 'd') * 64,
            'geometry': geometry,
            'properties': {
              'kind': kind,
              'zone': 'source:center',
              'basis': 'interval_class_order',
              'minimum_relief_m': 0,
              'depth_interval': {
                'id': 'source:center',
                'depth_min_m': 2,
                'depth_max_m': 4,
              },
              'provenance': provenance['provenance'],
            },
          },
      ];
      artifact['feature_collection'] = {
        'type': 'FeatureCollection',
        'features': features,
      };
      artifact['excluded_zone_count'] = 1;
      final view = ReliefMapView.fromSnapshots(body, dataset, [snapshot(data)]);
      expect(view.partial, true);
      final output = view.collection['features']! as List<Object?>;
      expect(
        jsonEncode((output.first! as Map<String, Object?>)['geometry']),
        jsonEncode(geometry),
      );
      expect(
        (output.first! as Map<String, Object?>)['properties'],
        containsPair('relief_type', 'deeper'),
      );
      expect(
        (output.last! as Map<String, Object?>)['properties'],
        containsPair('relief_type', 'shallower'),
      );
    },
  );

  test('requires measured zones and matching metadata', () {
    for (final mode in ['A', 'B', 'C']) {
      final data = reliefDepthContext(body, [dataset], mode: mode);
      final depths = WaterbodyDepths.fromJson(data);
      expect(depths.reliefSources.keys, mode == 'A' ? [dataset] : isEmpty);
    }
    final data = reliefDepthContext(body, [dataset]);
    data['datasets'] = [
      {'id': 'unrelated', 'title': 'Other'},
    ];
    expect(WaterbodyDepths.fromJson(data).reliefSources, isEmpty);
  });
}
