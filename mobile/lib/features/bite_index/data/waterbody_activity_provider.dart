import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/fishing_experience/data/experience_history_repository.dart';
import 'package:fishtactix/features/fishing_experience/domain/experience_context.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

typedef ActivityLocation = ({
  String id,
  double? latitude,
  double? longitude,
  double? meanDepthM,
});

class WaterbodyActivity {
  const new({
    required this.species,
    required this.index,
    required this.regional,
    this.geographyScope,
  });
  final String species;
  final double? index;
  final bool regional;
  final String? geographyScope;
}

/// One model assessment supplies both ranking and the displayed card value.
final ProviderFamily<WaterbodyActivity?, ActivityLocation>
waterbodyActivityProvider = Provider.autoDispose
    .family<WaterbodyActivity?, ActivityLocation>((ref, location) {
      final bundle = ref.watch(hybridBundleProvider).value;
      final fish = ref.watch(waterbodyFishProvider(location.id)).value;
      if (bundle == null || fish == null) return null;
      final now = ref.watch(activityClockProvider).value ?? DateTime.now();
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
      final facts =
          currentActivityFacts(
              now,
              latitude: location.latitude,
              longitude: location.longitude,
              meanDepthM: location.meanDepthM,
              waterTemperatureK: temperature?.valueAt(now),
              environment: {
                ...activityWeatherFacts(weather, now),
                'water_temperature_layer': temperature?.json['layer'],
              },
            )
            ..addAll(experienceContext(now, location.latitude))
            ..addAll(historyFacts);
      final regional = fish.species.isEmpty;
      WaterbodyActivity? best;
      for (final species in regional ? fish.basinSpecies : fish.species) {
        final model = bundle.modelFor(
          species.scientificName,
          family: species.family,
        );
        final index = model?.assess(now, facts).index;
        if (index != null && (best?.index == null || index > best!.index!)) {
          best = WaterbodyActivity(
            species: species.scientificName,
            index: index,
            regional: regional,
            geographyScope: fish.geographyScope,
          );
        }
      }
      return best;
    });
