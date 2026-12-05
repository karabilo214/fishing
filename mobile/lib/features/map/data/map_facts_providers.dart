import 'dart:async';

import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/map/data/map_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

typedef WaterbodySelection = ({String id, RiverSection? section});
typedef TravelSelection = ({
  String ownerId,
  String id,
  GridPoint from,
  RiverSection? section,
});

final StreamProviderFamily<WaterbodyFacts?, WaterbodySelection>
waterbodyFactsProvider = StreamProvider.autoDispose
    .family<WaterbodyFacts?, WaterbodySelection>((ref, selection) {
      final repository = ref.watch(mapRepositoryProvider);
      final owner = ref.watch(favoritesOwnerProvider);
      WaterbodyFacts? latest;
      DateTime? lastAttempt;
      if (owner != null) {
        ref.listen(activityClockProvider, (previous, next) {
          if (previous?.asData == null) return;
          final now = next.asData?.value;
          final facts = latest;
          if (now == null || facts == null || !facts.weatherIsStale(now)) {
            return;
          }
          final attempted = lastAttempt;
          if (attempted != null &&
              !attempted.isAfter(now) &&
              now.difference(attempted) <
                  ActivityWeatherRepository.retryAfter) {
            return;
          }
          lastAttempt = now;
          // The repository keeps a tapped river section at its own point.
          unawaited(
            repository
                .refreshWeather(facts)
                .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
          );
        });
      }
      return repository
          .watchWaterbody(selection.id, section: selection.section)
          .map((facts) => latest = facts);
    });

final StreamProviderFamily<SavedTravelEstimate?, TravelSelection>
savedTravelProvider = StreamProvider.autoDispose
    .family<SavedTravelEstimate?, TravelSelection>(
      (ref, selection) => ref
          .watch(mapRepositoryProvider)
          .watchTravel(
            selection.ownerId,
            selection.id,
            selection.from,
            section: selection.section,
          ),
    );
