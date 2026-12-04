import 'package:fishtactix/features/bite_index/domain/feeding_group.dart';
import 'package:fishtactix/features/bite_index/presentation/activity_gauge.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The fish mark of the UI kit, tinted to the text colour.
class FishIcon extends StatelessWidget {
  const new({this.size = 24, this.color, super.key});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/fish/fish.png',
    width: size,
    height: size * 20 / 38,
    color: color ?? IconTheme.of(context).color,
    excludeFromSemantics: true,
  );
}

/// Fish mark with the bite activity index (ADR-0013), or "soon" while the
/// model is not on the device: no value is ever made up.
class BiteIndexLabel extends StatelessWidget {
  const new({this.index, this.compact = false, this.color, super.key});

  /// 10–85 on the ADR-0013 scale; null until the model is delivered.
  final double? index;

  /// Only the value ("soon" / "62"), for lists with their own captions.
  final bool compact;

  /// Icon and text colour on a coloured card; the theme's otherwise.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final value = index;
    final text = value == null
        ? (compact ? l10n.biteIndexSoonShort : l10n.biteIndexSoon)
        : (compact
              ? NumberFormat.decimalPattern(
                  Localizations.localeOf(context).toLanguageTag(),
                ).format(value.round())
              : l10n.biteIndexValue(value.round()));

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // In a list each row already has its fish.
        if (!compact) ...[
          FishIcon(
            size: compact ? 22 : 28,
            color: color ?? theme.colorScheme.primary,
          ),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            text,
            style:
                (compact
                        ? theme.textTheme.bodyMedium
                        : theme.textTheme.titleSmall)
                    ?.copyWith(
                      color:
                          color ??
                          (value == null ? theme.colorScheme.outline : null),
                    ),
          ),
        ),
      ],
    );
  }
}

/// Fish of a waterbody with their own index (here: the feeding groups).
class BiteForecastList extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.biteForecastTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        for (final group in FeedingGroup.values)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                FishIcon(size: 26, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(child: Text(feedingGroupLabel(l10n, group))),
                const BiteIndexLabel(compact: true),
              ],
            ),
          ),
        Text(l10n.biteIndexSoonNote, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

String feedingGroupLabel(AppLocalizations l10n, FeedingGroup group) =>
    switch (group) {
      FeedingGroup.piscivores => l10n.fishGroupPiscivores,
      FeedingGroup.benthivores => l10n.fishGroupBenthivores,
      FeedingGroup.planktivores => l10n.fishGroupPlanktivores,
      FeedingGroup.herbivores => l10n.fishGroupHerbivores,
      FeedingGroup.omnivores => l10n.fishGroupOmnivores,
    };

/// Shared appearance for local and basin species; the index is not a percent.
class ActivitySpeciesRow extends StatelessWidget {
  const new({
    required this.label,
    required this.index,
    this.subtitle,
    super.key,
  });
  final String label;
  final double? index;
  final String? subtitle;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: BoxDecoration(
      border: Border(
        bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    ),
    child: Row(
      children: [
        FishIcon(size: 28, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.titleSmall),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(subtitle!, style: Theme.of(context).textTheme.labelSmall),
            ],
          ),
        ),
        const SizedBox(width: 12),
        ActivityGauge(
          index: index,
          size: 36,
          fontSize: 20,
          showPercent: false,
          continuousColor: true,
        ),
      ],
    ),
  );
}
