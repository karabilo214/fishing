import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/domain/activity_inputs.dart';
import 'package:fishtactix/features/bite_index/domain/activity_request.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/bite_index/domain/waterbody_activity.dart';
import 'package:fishtactix/features/fishing_experience/data/experience_history_repository.dart';
import 'package:fishtactix/features/fishing_session/data/active_fishing_preferences.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/species/domain/angling_species.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

export 'package:fishtactix/features/bite_index/domain/waterbody_activity.dart';

typedef ActivityLocation = ({
  String id,
  double? latitude,
  double? longitude,
  double? meanDepthM,
});

/// One model assessment supplies both ranking and the displayed card value.
final FutureProviderFamily<WaterbodyActivity?, ActivityLocation>
waterbodyActivityProvider = FutureProvider.autoDispose
    .family<WaterbodyActivity?, ActivityLocation>((ref, location) {
      final bundle = ref.watch(hybridBundleProvider).value;
      final fish = ref.watch(waterbodyFishProvider(location.id)).value;
      if (bundle == null || fish == null) return null;
      final session = ref.watch(homeFishingSessionProvider);
      final owner = ref.watch(fishingOwnerProvider);
      final selected = owner == null
          ? null
          : ref.watch(fishingTargetProvider(owner)).asData?.value;
      final targetName =
          selected ?? session?.input.targetSpecies?.scientificName;
      final target = targetName == null
          ? null
          : freshwaterAnglingName(targetName) ?? targetName;
      final method = session?.input.method;
      final provenSpecies = method == null
          ? const <String>{}
          : ref
                    .watch(fishingEquipmentEvidenceProvider(method))
                    .value?[location.id] ??
                const <String>{};
      final now = ref.watch(activityClockProvider).value;
      if (now == null) return null;
      final temperature = ref
          .watch(surfaceTemperatureProvider(location.id))
          .value;
      final weather = ref.watch(activityWeatherProvider(location.id)).value;
      final engine = bundle.experience;
      final historyFacts = engine == null || weather == null
          ? const <String, Object?>{}
          : ref
                    .watch(
                      experienceHistoryProvider((
                        id: location.id,
                        latitude: location.latitude,
                        longitude: location.longitude,
                        forecast: weather,
                        now: now,
                        policy:
                            engine.json['engineering_thresholds']!
                                as Map<String, Object?>,
                      )),
                    )
                    .value ??
                const <String, Object?>{};
      final weatherInputs = activityWeatherFacts(weather, now);
      final facts = activityForecastInputs(
        now,
        latitude: location.latitude,
        longitude: location.longitude,
        meanDepthM: location.meanDepthM,
        waterTemperatureK: temperature?.valueAt(now),
        waterTemperatureLayer: temperature?.json['layer'] as String?,
        forecast: weather,
        workingDepth: ref.watch(activeRigDepthProvider),
        historyFacts: historyFacts,
      );
      final local = fish.species.where(
        (species) => target == null || species.scientificName == target,
      );
      final regional = local.isEmpty;
      final candidates = [
        for (final species in regional ? fish.basinSpecies : local)
          if (target == null || species.scientificName == target)
            (name: species.scientificName, family: species.family),
      ];
      final request = ActivityRequest(location.id, now, facts, candidates);

      WaterbodyActivity? summarize(Map<String, HybridAssessment> assessments) {
        WaterbodyActivity? best;
        var bestUsesProvenEquipment = false;
        for (final entry in assessments.entries) {
          final species = entry.key;
          final assessment = entry.value;
          final index = assessment.index;
          if (index == null) continue;
          final usesProvenEquipment = provenSpecies.contains(species);
          if (best == null ||
              (usesProvenEquipment && !bestUsesProvenEquipment) ||
              (usesProvenEquipment == bestUsesProvenEquipment &&
                  index > best.index!)) {
            final known =
                assessment.known.length + (usesProvenEquipment ? 1 : 0);
            final total =
                assessment.known.length +
                assessment.missing.length +
                (method == null ? 0 : 1);
            bestUsesProvenEquipment = usesProvenEquipment;
            best = WaterbodyActivity(
              species: species,
              index: index,
              regional: regional,
              geographyScope: fish.geographyScope,
              completeness: total == 0 ? null : known / total,
              forecastUpdatedAt: weatherInputs.isEmpty
                  ? null
                  : weather?.updatedAt,
            );
          }
        }
        return best;
      }

      return bundle.evaluateInBackground == null
          ? summarize(bundle.assessLocally(request))
          : bundle.assess(request).then(summarize);
    });
