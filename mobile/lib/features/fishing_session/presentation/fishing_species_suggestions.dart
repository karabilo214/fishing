import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/presentation/bite_index_label.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _visibleSpeciesLimit = 5;

/// Local model suggestions; regional candidates do not establish presence.
class FishingSpeciesSuggestionsPanel extends ConsumerStatefulWidget {
  const new({
    required this.owner,
    required this.sessionId,
    this.waterbodyId,
    super.key,
  });
  final String owner;
  final String sessionId;
  final String? waterbodyId;

  @override
  ConsumerState<FishingSpeciesSuggestionsPanel> createState() =>
      _FishingSpeciesSuggestionsPanelState();
}

class _FishingSpeciesSuggestionsPanelState
    extends ConsumerState<FishingSpeciesSuggestionsPanel> {
  late final MediaOwnerContext access = ref.read(mediaOwnerContextProvider);

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(mediaOwnerContextProvider);
    if (current.ownerId != widget.owner ||
        access.ownerId != widget.owner ||
        current.sessionEpoch != access.sessionEpoch) {
      return const SizedBox.shrink();
    }
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final bundle = ref.watch(hybridBundleProvider).asData?.value;
    final target = ref.watch(fishingTargetProvider(widget.owner)).asData?.value;
    final targetLabel = target == null || bundle == null
        ? target
        : activitySpeciesLabel(l, bundle, target);
    final data = ref
        .watch(
          fishingSpeciesSuggestionsProvider((
            owner: widget.owner,
            id: widget.sessionId,
          )),
        )
        .asData
        ?.value;
    final items = bundle == null
        ? const <FishingSpeciesSuggestion>[]
        : [
            for (final item
                in data?.items ?? const <FishingSpeciesSuggestion>[])
              if (item.assessment.index?.isFinite == true) item,
          ].take(_visibleSpeciesLimit).toList();

    final body = widget.waterbodyId;
    final fish = body == null
        ? null
        : ref.watch(waterbodyFishProvider(body)).asData?.value;
    final candidates = fish == null
        ? const <LocalFish>[]
        : fish.species.isNotEmpty
        ? fish.species
        : fish.basinSpecies;
    final assessed = {for (final item in items) item.scientificName};
    final others = candidates
        .where((fish) => !assessed.contains(fish.scientificName))
        .take(_visibleSpeciesLimit - items.length)
        .toList();

    final key = (owner: widget.owner, id: widget.sessionId);
    final rigs = ref.watch(tackleItemsProvider(widget.owner)).asData?.value;
    final selected = ref.watch(fishingRigProvider(key)).asData?.value;
    final available = rigs?.where((item) => item.eligible).toList() ?? [];
    final format = MeasurementFormatter(
      units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
      l10n: l,
    );
    final selectedId = available.any((item) => item.id == selected?.id)
        ? selected!.id
        : '';
    Future<void> selectRig(String? value) async {
      final saved = await ref
          .read(fishingSpeciesSuggestionsRepositoryProvider)
          .selectRig(
            widget.owner,
            widget.sessionId,
            value == '' ? null : value,
          );
      if (!saved &&
          context.mounted &&
          ref.read(mediaOwnerContextProvider).sessionEpoch ==
              access.sessionEpoch) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.fishingSaveFailed)));
      }
    }

    return Card(
      key: const ValueKey('fishing-suggested-species'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.fishingSuggestedTitle, style: theme.textTheme.titleMedium),
            if (targetLabel != null)
              Text(
                '${l.fishingTarget} · $targetLabel',
                style: theme.textTheme.bodySmall,
              ),
            if (available.isNotEmpty)
              DropdownButtonFormField<String>(
                key: ValueKey('fishing-rig-$selectedId'),
                decoration: InputDecoration(labelText: l.fishingRig),
                isExpanded: true,
                initialValue: selectedId,
                items: [
                  DropdownMenuItem(value: '', child: Text(l.fishingNoRig)),
                  for (final rig in available)
                    DropdownMenuItem(
                      value: rig.id,
                      child: Text(
                        rig.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: selectRig,
              ),
            if ((others.isNotEmpty && fish!.species.isEmpty) ||
                (items.isNotEmpty && data?.regional == true)) ...[
              const SizedBox(height: 4),
              Text(
                l.fishingSuggestedRegional,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            if (items.isEmpty && others.isEmpty)
              Text(
                data?.unavailableReason == 'waterbody_unknown'
                    ? l.fishingSuggestedChooseWaterbody
                    : l.fishingSuggestedUnavailable,
                style: theme.textTheme.bodyMedium,
              )
            else ...[
              for (final item in items)
                InkWell(
                  onTap: () async {
                    await ref
                        .read(fishingSpeciesSuggestionsRepositoryProvider)
                        .selectTarget(widget.owner, item.scientificName);
                  },
                  child: ActivitySpeciesRow(
                    key: ValueKey('fishing-suggested-${item.scientificName}'),
                    label: activitySpeciesLabel(
                      l,
                      bundle!,
                      item.scientificName,
                    ),
                    index: item.index,
                    scientificName: item.scientificName,
                    selected: target == item.scientificName,
                    subtitle: item.assessment.assessedDepthM == null
                        ? null
                        : l.activityDepthLayer(
                            format.length(item.assessment.assessedDepthM),
                          ),
                  ),
                ),
              for (final fish in others)
                ListTile(
                  key: ValueKey('fishing-suggested-${fish.scientificName}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    bundle == null
                        ? fish.scientificName
                        : activitySpeciesLabel(l, bundle, fish.scientificName),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
