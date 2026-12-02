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
    .family<WaterbodyFacts?, WaterbodySelection>(
      (ref, selection) => ref
          .watch(mapRepositoryProvider)
          .watchWaterbody(selection.id, section: selection.section),
    );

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
