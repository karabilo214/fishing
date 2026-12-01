import 'dart:convert';
import 'dart:io';

import 'package:fishtactix/features/fishing_experience/domain/experience_events.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'event histories match Python without future or missing input leakage',
    () {
      final fixture = jsonDecode(
        File('../tools/bite_research/fixtures/fishing_experience_events.json')
            .readAsStringSync(),
      ) as Map<String, Object?>;
      for (final raw in fixture['cases']! as List<Object?>) {
        final c = raw! as Map<String, Object?>;
        final actual = ExperienceEvents.derive(
          rows: (c['rows']! as List<Object?>).cast<Map<String, Object?>>(),
          now: DateTime.parse(fixture['now']! as String),
          policy: fixture['policy']! as Map<String, Object?>,
        );
        expect(actual, c['expected'], reason: c['name']! as String);
      }
    },
  );

  test(
    'matches Python for unknown, correlated, conflicting and scoped rules',
    () {
      final fixture = jsonDecode(
        File('../tools/bite_research/fixtures/fishing_experience_parity.json')
            .readAsStringSync(),
      ) as Map<String, Object?>;
      for (final raw in fixture['cases']! as List<Object?>) {
        final c = raw! as Map<String, Object?>;
        final engine = FishingExperienceEngine(jsonEncode(c['package']));
        final result = engine.evaluate(
          family: c['family']! as String,
          species: c['species']! as String,
          facts: c['facts']! as Map<String, Object?>,
          occupiedGroups: (c['occupied_groups']! as List<Object?>)
              .cast<String>()
              .toSet(),
        );
        expect(result, c['expected'], reason: c['name']! as String);
        expect(
          FishingExperienceEngine.applyIndex(
            (c['base_index']! as num).toDouble(),
            result,
          ),
          c['expected_index'],
        );
        expect(FishingExperienceEngine.applyIndex(null, result), isNull);
      }
    },
  );

  test(
    'loads the real offline package and retains the experimental source audit',
    () {
      final engine = FishingExperienceEngine(
        File('assets/models/fishing_experience.json').readAsStringSync(),
      );
      expect(engine.familyFor('Tinca tinca'), 'Tincidae');
      final result = engine.evaluate(
        family: 'Tincidae',
        species: 'Tinca tinca',
        facts: {'diel_phase': 'dawn', 'water_environment': 'freshwater'},
      );
      expect(result['experimental'], true);
      expect(result['delta']! as num, greaterThan(0));
      expect(
        result['missing']! as List<Object?>,
        contains('rain_duration_hours'),
      );
      expect(
        (engine.json['counts']!
            as Map<String, Object?>)['total_observations_and_hypotheses'],
        greaterThanOrEqualTo(500),
      );
    },
  );
}
