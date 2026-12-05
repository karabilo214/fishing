import 'dart:convert';
import 'dart:io';

import 'package:fishtactix/features/bite_index/data/activity_worker.dart';
import 'package:fishtactix/features/bite_index/domain/activity_request.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_bundle.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_engine.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_model.dart';
import 'package:fishtactix/features/species/domain/angling_species.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final species = <ActivitySpecies>[
    for (final name in anglingSpecies(AnglingWater.freshwater))
      (name: name, family: null),
  ];
  final date = DateTime.utc(2026, 7, 1, 5);
  String read(String name) =>
      File('assets/models/$name.json').readAsStringSync();

  test(
    'bundled subset preserves models, labels and complete assessments',
    () async {
      final source = read('hybrid_activity');
      final labels = jsonDecode(read('fish_names')) as Map<String, Object?>;
      final experience = read('fishing_experience');
      final original = HybridBundle(
        source,
        localizedNames: labels['names']! as Map<String, Object?>,
        experience: FishingExperienceEngine(experience),
      );
      final worker = ActivityWorker();
      addTearDown(worker.close);
      final runtime = await worker.start(read('activity_runtime'), experience);

      expect(runtime.baseVersion, original.baseVersion);
      expect(runtime.version, original.version);
      expect(runtime.json['taxa'], hasLength(species.length));
      for (final fish in species) {
        expect(
          runtime.modelFor(fish.name)!.json['biology_definitions'],
          original.modelFor(fish.name)!.json['biology_definitions'],
        );
        expect(
          jsonEncode(runtime.validation('shared/${fish.name}')),
          jsonEncode(original.validation('shared/${fish.name}')),
          reason: fish.name,
        );
        for (final locale in ['uk', 'ru', 'en']) {
          expect(
            runtime.displayName(fish.name, locale),
            original.displayName(fish.name, locale),
          );
        }
      }

      final facts = currentActivityFacts(
        date,
        latitude: 50,
        longitude: 30,
        waterTemperatureK: 293.15,
        meanDepthM: 5,
        environment: {'sea_level_pressure': 101325, 'wind_speed': 2},
      );
      final baseline = ActivityRequest('lake', date, facts, species);
      final requests = [
        baseline,
        ActivityRequest('lake', date, facts, species.take(5)),
        ActivityRequest('river', date, facts, species),
        ActivityRequest('lake', date, {
          ...facts,
          'water_temperature': 301.15,
        }, species),
        ActivityRequest(
          'lake',
          date.add(const Duration(minutes: 1)),
          facts,
          species,
        ),
        ActivityRequest('lake', date, const {}, species),
        baseline,
      ];
      final results = await Future.wait(requests.map(worker.assess));
      for (var i = 0; i < requests.length; i++) {
        final expected = original.assessLocally(requests[i]);
        expect(
          results[i].map((name, result) => MapEntry(name, _snapshot(result))),
          expected.map((name, result) => MapEntry(name, _snapshot(result))),
        );
      }
    },
  );

  test('disposing a worker completes requests already submitted', () async {
    final worker = ActivityWorker();
    addTearDown(worker.close);
    await worker.start(read('activity_runtime'), read('fishing_experience'));
    final request = worker.assess(
      ActivityRequest('lake', date, const {}, species),
    );
    final finished = expectLater(request, throwsStateError);
    worker.close();
    await finished;
  });
}

List<Object?> _snapshot(HybridAssessment result) => [
  result.index,
  result.scores,
  result.branchIndices,
  result.known,
  result.missing,
  result.outside,
  result.invalid,
  result.extrapolationFactor,
  result.assessedDepthM,
  result.thermalScope,
  result.thermalSource,
  result.biology.map(
    (name, component) => MapEntry(name, (
      component.value,
      component.missing.join(','),
      component.source,
    )),
  ),
  if (result is ExperienceAssessment) result.experience,
];
