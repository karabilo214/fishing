import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// What the map knows about the tapped waterbody. Depths come only from
/// sources: the mode says what kind they are, estimates are labelled, and
/// the card always warns that it is not for navigation (AC-003).
class WaterbodyCard extends StatelessWidget {
  const new({
    required this.summary,
    required this.depths,
    required this.format,
    required this.onClose,
    this.savedAt,
    super.key,
  });

  final WaterbodySummary summary;
  final WaterbodyDepths depths;
  final MeasurementFormatter format;
  final VoidCallback onClose;

  /// Set when the facts are a saved copy shown without a network.
  final DateTime? savedAt;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final min = depths.deepestMinM;
    final max = depths.deepestMaxM;
    final mean = depths.meanDepthM;
    final saved = savedAt;

    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    summary.name ?? l10n.mapUnnamedWaterbody,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  icon: const Icon(Icons.close),
                  onPressed: onClose,
                ),
              ],
            ),
            if (saved != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off, size: 16),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        l10n.mapSavedOffline(
                          DateFormat.yMMMd(
                            Localizations.localeOf(context).toLanguageTag(),
                          ).format(saved.toLocal()),
                        ),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            Chip(
              avatar: Icon(_modeIcon(depths.mode), size: 18),
              label: Text(_modeLabel(depths.mode, l10n)),
            ),
            if (min != null && max != null) ...[
              const SizedBox(height: 8),
              Text(l10n.depthDeepest, style: theme.textTheme.bodyMedium),
              Text(
                '${format.length(min, fractionDigits: 0)} – '
                '${format.length(max, fractionDigits: 0)}',
                style: theme.textTheme.titleMedium,
              ),
            ],
            if (mean != null) ...[
              const SizedBox(height: 8),
              Text(l10n.depthMean, style: theme.textTheme.bodyMedium),
              Text(
                depths.meanDepthModelled
                    ? '≈ ${format.length(mean)} (${l10n.depthEstimate})'
                    : format.length(mean),
                style: theme.textTheme.titleMedium,
              ),
            ],
            if (depths.attributions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                l10n.depthSources(depths.attributions.join(', ')),
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 6),
                Text(
                  l10n.mapNotForNavigation,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _modeLabel(DepthMode mode, AppLocalizations l10n) =>
      switch (mode) {
        DepthMode.measured => l10n.depthModeMeasured,
        DepthMode.general => l10n.depthModeGeneral,
        DepthMode.none => l10n.depthModeNone,
      };

  static IconData _modeIcon(DepthMode mode) => switch (mode) {
    DepthMode.measured => Icons.layers,
    DepthMode.general => Icons.straighten,
    DepthMode.none => Icons.layers_clear,
  };
}
