import 'dart:convert';
import 'dart:io';

import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/domain/biological_functions.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'all four weather inputs change the learned response on a real source case',
    () {
      final bundle = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
      );
      final fixture = jsonDecode(
        File('../tools/bite_research/fixtures/shared_mobile_parity.json')
            .readAsStringSync(),
      ) as Map<String, Object?>;
      final row = (fixture['cases']! as List<Object?>)
          .cast<Map<String, Object?>>()
          .firstWhere(
            (r) =>
                r['scientific_name'] == 'Esox masquinongy' &&
                (r['features']! as Map<String, Object?>).containsKey(
                  'wind_speed',
                ),
          );
      final model = bundle.modelFor('Esox masquinongy')!;
      final ranges = model.json['numeric_ranges']! as Map<String, Object?>;
      final facts = row['features']! as Map<String, Object?>;
      for (final field in [
        'sea_level_pressure',
        'wind_speed',
        'relative_humidity',
        'precipitation',
      ]) {
        final range = (ranges[field]! as List<Object?>).cast<num>();
        final a = model.predict({
          ...facts,
          field: range[0] + (range[1] - range[0]) * 0.25,
        })['neural']!;
        final b = model.predict({
          ...facts,
          field: range[0] + (range[1] - range[0]) * 0.75,
        })['neural']!;
        expect((a - b).abs(), greaterThan(1e-8), reason: field);
      }
    },
  );
  test(
    'valid colder and hotter water lowers the index smoothly without hiding it',
    () {
      final bundle = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
      );
      final original = bundle.modelFor('Esox lucius')!;
      final model = original;
      expect(model.json['domain_policy'], 'soft-temperature-support/v1');
      final range =
          (model.json['numeric_ranges']!
                  as Map<String, Object?>)['water_temperature']!
              as List<Object?>;
      final lo = (range[0]! as num).toDouble();
      final hi = (range[1]! as num).toDouble();
      double index(double temperature) => model.assess(
        DateTime(2026, 6, 1, 12),
        {'water_temperature': temperature},
      ).index!;
      expect(index(273.85), greaterThanOrEqualTo(10));
      expect(index(273.85), lessThan(index(lo)));
      expect(index(lo - 1e-7), closeTo(index(lo), 1e-5));
      expect(index(hi + 4), lessThanOrEqualTo(index(hi)));
      expect(index(hi + 8), lessThanOrEqualTo(index(hi + 4)));
    },
  );
  test(
    'a real cooler depth layer can replace overheated surface conditions',
    () {
      final bundle = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
      );
      final original = bundle.modelFor('Esox lucius')!;
      final model = original;
      expect(model.json['domain_policy'], 'soft-temperature-support/v1');
      final now = DateTime.utc(2026, 6, 1, 12);
      final surface = model.assess(now, {
        'water_temperature': 303.15,
        'water_temperature_layer': 'surface_mixed',
      });
      final profileFacts = <String, Object?>{
        'water_temperature': 303.15,
        'water_temperature_layer': 'surface_mixed',
        'water_temperature_profile': [
          {
            'depth_m': 0.0,
            'temperature_k': 303.15,
            'source_id': 'measured-profile-fixture',
            'method': 'measured',
            'valid_at': now.toIso8601String(),
          },
          {
            'depth_m': 4.0,
            'temperature_k': 285.15,
            'source_id': 'measured-profile-fixture',
            'method': 'measured',
            'valid_at': now.toIso8601String(),
          },
        ],
      };
      final general = model.assess(now, profileFacts);
      expect(general.index, surface.index);
      expect(general.assessedDepthM, isNull);
      final unavailable = model.assess(now, {
        ...profileFacts,
        'working_depth_m': {'min': 8, 'max': 10},
      });
      expect(unavailable.index, surface.index);
      expect(unavailable.assessedDepthM, isNull);
      final surfaceOnly = model.assess(now, {
        ...profileFacts,
        'working_depth_m': {'min': 0, 'max': 1},
      });
      expect(surfaceOnly.assessedDepthM, 0);
      expect(surfaceOnly.index, closeTo(surface.index!, 1e-9));
      final layers = model.assess(now, {
        ...profileFacts,
        'working_depth_m': {'min': 1, 'max': 5},
      });
      expect(layers.index, greaterThan(surface.index!));
      expect(layers.assessedDepthM, 4);
      expect(layers.assessedTemperatureK, 285.15);
      expect(layers.thermalScope, 'known_temperature_profile');
      final unknown = model.assess(now, {
        'water_temperature': 303.15,
        'water_temperature_layer': 'surface_mixed',
        'fishing_depth_m': 8.0,
      });
      expect(unknown.known, isNot(contains('water_temperature')));
      expect(unknown.thermalScope, 'temperature_unknown_at_selected_depth');
      expect(unknown.extrapolationFactor, 1);
    },
  );
  test('malformed water temperature cannot publish an activity index', () {
    final bundle = HybridBundle(
      File('assets/models/hybrid_activity.json').readAsStringSync(),
    );
    final original = bundle.modelFor('Esox lucius')!;
    final guarded = HybridActivityModel({
      ...original.json,
      'domain_policy': 'soft-temperature-support/v1',
    });
    final result = guarded.assess(DateTime(2026, 6), {
      'water_temperature': 400.0,
    });
    expect(result.outside, contains('water_temperature'));
    expect(result.index, isNull);
  });
  test(
    'current weather reaches model inputs with physical units and zero rain',
    () {
      final facts = currentActivityFacts(
        DateTime(2026, 6, 1, 12),
        environment: {
          'sea_level_pressure': 101560.0,
          'wind_speed': 2.95,
          'relative_humidity': 0.9755,
          'precipitation': 0.0,
        },
      );
      expect(facts['sea_level_pressure'], 101560);
      expect(facts['wind_speed'], 2.95);
      expect(facts['relative_humidity'], 0.9755);
      expect(facts['precipitation'], 0);
    },
  );
  test('all ten biological functions evaluate source-bound conditions', () {
    const source = 'https://example.org/biological-test-fixture';
    final definitions = <String, Object?>{
      'temperature': {
        'kind': 'optimum',
        'field': 'water_temperature',
        'optimum': 290.0,
        'width': 5.0,
        'source': source,
      },
      'oxygen': {
        'kind': 'supply_demand',
        'fields': ['oxygen_supply', 'oxygen_demand'],
        'supply_unit': 'kg/s',
        'demand_unit': 'kg/s',
        'source': source,
      },
      'reproductive_phase': {
        'kind': 'all',
        'components': [
          {
            'kind': 'range',
            'field': 'calendar_month',
            'preferred_range': [4.0, 5.0],
            'source': source,
          },
          {
            'kind': 'range',
            'field': 'water_temperature',
            'preferred_range': [275.0, 292.0],
            'source': source,
          },
        ],
        'source': source,
      },
      'growth_metabolism': {
        'kind': 'growth',
        'field': 'fish_age_years',
        'growth_k_per_year': 0.2,
        'source': source,
      },
      'habitat_depth': {
        'kind': 'range',
        'field': 'fishing_depth_m',
        'preferred_range': [1.0, 5.0],
        'source': source,
      },
      'feeding_depth': {
        'kind': 'range',
        'field': 'feeding_zone_depth_m',
        'preferred_range': [1.0, 3.0],
        'source': source,
      },
      'food_base': {
        'kind': 'food_overlap',
        'field': 'available_food',
        'preferred': ['finfish', 'insects'],
        'source': source,
      },
      'daily_behavior': {
        'kind': 'category',
        'field': 'verified_solar_phase',
        'preferred': ['day'],
        'source': source,
      },
      'current': {
        'kind': 'category',
        'field': 'current_class',
        'preferred': ['still'],
        'source': source,
      },
      'vegetation': {
        'kind': 'fraction',
        'field': 'vegetation_fraction',
        'source': source,
      },
    };
    final result = biologicalCorrespondence(definitions, {
      'water_temperature': 290.0,
      'oxygen_supply': 0.5,
      'oxygen_demand': 1.0,
      'calendar_month': 4.0,
      'fish_age_years': 2.0,
      'fishing_depth_m': 2.0,
      'feeding_zone_depth_m': 2.0,
      'available_food': ['finfish'],
      'verified_solar_phase': 'day',
      'current_class': 'still',
      'vegetation_fraction': 0.7,
    });
    expect(result.length, 10);
    expect(result.values.every((r) => r.value != null), isTrue);
    expect(result['oxygen']!.value, 0.5);
    expect(result['food_base']!.value, 0.5);
    expect(result['growth_metabolism']!.value, closeTo(0.670320046, 1e-8));
    final missing = biologicalCorrespondence(definitions, {
      'water_temperature': 290.0,
    });
    expect(missing['oxygen']!.value, isNull);
    expect(missing['habitat_depth']!.value, isNull);
  });
}
