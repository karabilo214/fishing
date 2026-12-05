import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/presentation/bite_index_label.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/tackle/data/tackle_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Local model suggestions; regional candidates do not establish presence.
class FishingSpeciesSuggestionsPanel extends ConsumerStatefulWidget {
  const new({required this.owner, required this.sessionId, super.key});
  final String owner;
  final String sessionId;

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
          ].take(5).toList();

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
            if (items.isNotEmpty && data!.regional) ...[
              const SizedBox(height: 4),
              Text(
                l.fishingSuggestedRegional,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            if (items.isEmpty)
              Text(
                data?.unavailableReason == 'waterbody_unknown'
                    ? l.fishingSuggestedChooseWaterbody
                    : l.fishingSuggestedUnavailable,
                style: theme.textTheme.bodyMedium,
              )
            else
              for (final item in items)
                ActivitySpeciesRow(
                  key: ValueKey('fishing-suggested-${item.scientificName}'),
                  label: activitySpeciesLabel(l, bundle!, item.scientificName),
                  index: item.index,
                  scientificName: item.scientificName,
                  subtitle: item.assessment.assessedDepthM == null
                      ? null
                      : l.activityDepthLayer(
                          format.length(item.assessment.assessedDepthM),
                        ),
                ),
          ],
        ),
      ),
    );
  }
}
