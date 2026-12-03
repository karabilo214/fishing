import 'dart:async';

import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_session_entry.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/map/data/map_facts_providers.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/waterbody_card.dart';
import 'package:fishtactix/features/map/presentation/waterbody_selection_distance.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendations_section.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/features/weather/presentation/weather_controller.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Full local view of the selected catalog waterbody. Opening this route never
/// requests a road route or creates an AI operation.
class WaterbodyDetailsScreen extends ConsumerWidget {
  const new({
    required this.waterbodyId,
    this.section,
    this.offline = false,
    super.key,
  });
  final String waterbodyId;
  final RiverSection? section;
  final bool offline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final selected = ref.watch(
      waterbodyFactsProvider((id: waterbodyId, section: section)),
    );
    final facts = selected.value;
    final owner = ref.watch(favoritesOwnerProvider);
    final origin = ref.watch(weatherFactsProvider).value?.point;
    final units = ref.watch(displayUnitsProvider).value ?? const DisplayUnits();
    final format = MeasurementFormatter(units: units, l10n: l10n);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.waterbodyDetailsTitle)),
      body: SafeArea(
        top: false,
        child: facts == null
            ? Center(
                child: selected.isLoading
                    ? const CircularProgressIndicator()
                    : Text(l10n.waterbodyDataUnknown),
              )
            : Consumer(
                builder: (context, ref, child) {
                  final favorite = owner == null
                      ? null
                      : ref
                            .watch(
                              isFavoriteProvider((owner, facts.summary.id)),
                            )
                            .value;
                  final route = owner == null || origin == null
                      ? null
                      : ref
                            .watch(
                              savedTravelProvider((
                                ownerId: owner,
                                id: facts.summary.id,
                                from: origin,
                                section: section,
                              )),
                            )
                            .value;
                  return SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: FishingSessionEntry(
                            initialInput: FishingStartInput(
                              placeName: facts.summary.name,
                              waterbodyId: waterbodyId,
                              point: facts.weatherLocation,
                              section: section == null
                                  ? null
                                  : GridPoint.rounded(
                                      section!.latitude,
                                      section!.longitude,
                                    ),
                            ),
                          ),
                        ),
                        WaterbodyCard(
                          summary: facts.summary,
                          depths: facts.depths,
                          format: format,
                          expanded: true,
                          onClose: () => Navigator.of(context).pop(),
                          savedAt: offline ? facts.fetchedAt : null,
                          details: facts.details,
                          distanceM: waterbodySelectionDistance(facts, origin),
                          weather: facts.weather,
                          weatherSavedAt: facts.weatherFetchedAt,
                          travel: route?.estimate,
                          travelSavedAt: route?.fetchedAt,
                          section: facts.section,
                          favorite: favorite,
                          onToggleFavorite: owner == null || favorite == null
                              ? null
                              : () => unawaited(
                                  _toggleFavorite(ref, owner, facts, favorite),
                                ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Text(l10n.waterbodyRulesNotice),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Text(
                            section == null
                                ? l10n.waterbodyAnalysisWholeWaterbody
                                : l10n.waterbodyAnalysisCatalogPoint,
                          ),
                        ),
                        RecommendationsSection(
                          waterbodies: [_suggested(facts)],
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }

  static SuggestedWaterbody _suggested(WaterbodyFacts facts) =>
      SuggestedWaterbody(
        id: facts.summary.id,
        name: facts.summary.name,
        names: facts.summary.names,
        kind: switch (facts.details?.kind) {
          WaterbodyKind.lake => 'lake',
          WaterbodyKind.river => 'river',
          WaterbodyKind.reservoir => 'reservoir',
          WaterbodyKind.regulatedLake => 'regulated_lake',
          _ => null,
        },
        areaM2: facts.details?.areaM2,
        latitude: facts.details?.centroidLatitude,
        longitude: facts.details?.centroidLongitude,
        distanceM: null,
        favorite: false,
      );

  static Future<void> _toggleFavorite(
    WidgetRef ref,
    String owner,
    WaterbodyFacts facts,
    bool favorite,
  ) {
    final bounds = facts.outline?.bounds;
    return ref
        .read(favoritesRepositoryProvider)
        .setFavorite(
          owner,
          waterbodyId: facts.summary.id,
          favorite: !favorite,
          name: facts.summary.name,
          latitude:
              facts.section?.latitude ??
              facts.details?.centroidLatitude ??
              (bounds == null
                  ? null
                  : (bounds.minLatitude + bounds.maxLatitude) / 2),
          longitude:
              facts.section?.longitude ??
              facts.details?.centroidLongitude ??
              (bounds == null
                  ? null
                  : (bounds.minLongitude + bounds.maxLongitude) / 2),
        );
  }
}
