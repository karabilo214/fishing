import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/photo_analysis/domain/photo_analysis.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class FishingCastingTacticsDialog extends ConsumerWidget {
  const new({required this.title, required this.tactics, super.key});

  final String title;
  final CastingPointTactics tactics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final formatter = MeasurementFormatter(
      units: ref.watch(displayUnitsProvider).value ?? const DisplayUnits(),
      l10n: l10n,
    );
    final range = tactics.depthRange;
    final minimum = range == null ? null : formatter.length(range.minM);
    final maximum = range?.maxM;
    final depthRange = minimum == null
        ? null
        : maximum == null
        ? '≥ $minimum'
        : '$minimum–${formatter.length(maximum)}';
    final cards = [
      (label: l10n.mediaTackle, icon: Icons.phishing, data: tactics.tackle),
      (
        label: l10n.fishingCastingRetrieve,
        icon: Icons.waves,
        data: tactics.retrieve,
      ),
      (
        label: l10n.fishingDepths,
        icon: Icons.layers_outlined,
        data: (
          title: depthRange == null
              ? tactics.depths.title
              : '${tactics.depths.title} ($depthRange)',
          detail: tactics.depths.detail,
        ),
      ),
    ];
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: theme.colorScheme.primary,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.onPrimary,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                    color: theme.colorScheme.onPrimary,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      for (final (:label, :icon, :data) in cards)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: theme.colorScheme.surface,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 4,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        label,
                                        style: theme.textTheme.titleSmall,
                                      ),
                                    ),
                                    Icon(icon, size: 20),
                                  ],
                                ),
                                Text(
                                  data.title,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  data.detail,
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
