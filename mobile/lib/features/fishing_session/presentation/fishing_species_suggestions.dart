import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/presentation/activity_gauge.dart';
import 'package:fishtactix/features/bite_index/presentation/bite_index_label.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_species_suggestions.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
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

    return Card(
      key: const ValueKey('fishing-suggested-species'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.fishingSuggestedTitle, style: theme.textTheme.titleMedium),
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
                data?.waterbodyId == null
                    ? l.fishingSuggestedChooseWaterbody
                    : l.fishingSuggestedUnavailable,
                style: theme.textTheme.bodyMedium,
              )
            else
              for (final item in items)
                Padding(
                  key: ValueKey('fishing-suggested-${item.scientificName}'),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      FishIcon(size: 28, color: theme.colorScheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          activitySpeciesLabel(l, bundle!, item.scientificName),
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      const SizedBox(width: 12),
                      ActivityGauge(
                        index: item.index,
                        size: 48,
                        showPercent: false,
                        continuousColor: true,
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
