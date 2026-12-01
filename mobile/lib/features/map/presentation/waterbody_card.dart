import 'dart:math' as math;

import 'package:fishtactix/core/theme/app_colors.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/features/weather/presentation/weather_labels.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// What the map knows about the tapped waterbody. Depths come only from
/// sources: the mode says what kind they are, estimates are labelled, and
/// the card always warns that it is not for navigation (AC-003).
class WaterbodyCard extends ConsumerWidget {
  const new({
    required this.summary,
    required this.depths,
    required this.format,
    required this.onClose,
    this.savedAt,
    this.details,
    this.distanceM,
    this.weather,
    this.travel,
    this.waterTemperatureK,
    this.section,
    this.favorite,
    this.onToggleFavorite,
    super.key,
  });

  final WaterbodySummary summary;
  final WaterbodyDepths depths;
  final MeasurementFormatter format;
  final VoidCallback onClose;

  /// Closer than the precision of an approximate position.
  static const nearM = 1000.0;

  /// Set when the facts are a saved copy shown without a network.
  final DateTime? savedAt;

  final WaterbodyDetails? details;

  /// From the user's approximate position; null without one.
  final double? distanceM;

  /// Current weather over the waterbody.
  final ForecastFacts? weather;

  /// By car from the user's position; null until known or without a network.
  final TravelEstimate? travel;

  /// Source water measurement in kelvins; never the air temperature.
  final double? waterTemperatureK;
  final RiverSection? section;

  /// Null hides the star (no owner yet).
  final bool? favorite;
  final VoidCallback? onToggleFavorite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final min = depths.deepestMinM;
    final max = depths.deepestMaxM;
    final mean = depths.meanDepthM;
    final saved = savedAt;
    final now = ref.watch(activityClockProvider).value ?? DateTime.now();
    final selected = section;
    final estimate = selected == null
        ? ref.watch(surfaceTemperatureProvider(summary.id)).value
        : ref
              .watch(
                sectionSurfaceTemperatureProvider((
                  id: summary.id,
                  latitude: selected.latitude,
                  longitude: selected.longitude,
                )),
              )
              .value;
    final estimatedTemperatureK = estimate?.valueAt(now);
    final displayedTemperatureK = waterTemperatureK ?? estimatedTemperatureK;
    final waterTemperature = displayedTemperatureK == null
        ? '—'
        : waterTemperatureK != null
        ? format.temperature(waterTemperatureK)
        : '≈ ${format.temperature(estimatedTemperatureK)} '
              '(${l10n.depthEstimate})';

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
                if (favorite case final bool isFavorite)
                  IconButton(
                    tooltip: isFavorite
                        ? l10n.favoriteRemove
                        : l10n.favoriteAdd,
                    icon: Icon(
                      isFavorite ? Icons.star : Icons.star_border,
                      color: isFavorite ? Colors.amber.shade700 : null,
                    ),
                    onPressed: onToggleFavorite,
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
            LayoutBuilder(
              builder: (context, constraints) {
                final current = weather?.current;
                final sky = skyOf(current?.symbol);
                final routeDistance = format.distance(
                  travel?.distanceM,
                  fractionDigits: 0,
                );
                final distance = distanceM == null
                    ? null
                    : format.distance(
                        distanceM,
                        fractionDigits: distanceM! >= 10000 ? 0 : 1,
                      );
                final facts = <Widget>[
                  if (details case final WaterbodyDetails d)
                    _WaterbodyFact(
                      icon: Icons.water_outlined,
                      label: _kindLabel(d.kind, l10n),
                      value: d.kind == WaterbodyKind.river
                          ? l10n.waterbodyRiverSection
                          : format.area(d.areaM2),
                    ),
                  if (distanceM case final double m)
                    _WaterbodyFact(
                      icon: Icons.near_me_outlined,
                      label: l10n.mapMyLocation,
                      value: m < nearM ? l10n.waterbodyNearYou : '≈ $distance',
                    ),
                  if (travel case final TravelEstimate t)
                    _WaterbodyFact(
                      icon: Icons.directions_car_outlined,
                      label: t.found
                          ? l10n.waterbodyCarTravel
                          : l10n.waterbodyNoRoad,
                      value: t.found
                          ? '${_duration(t.durationS!, l10n)} · '
                                '$routeDistance'
                          : '—',
                    ),
                  _WaterbodyFact(
                    icon: Icons.water_drop_outlined,
                    label: l10n.surfaceWaterTemperature,
                    value: 't = $waterTemperature',
                  ),
                  if (mean != null)
                    _WaterbodyFact(
                      icon: Icons.height,
                      label: l10n.depthMean,
                      value: depths.meanDepthModelled
                          ? '≈ ${format.length(mean)} (${l10n.depthEstimate})'
                          : format.length(mean),
                    ),
                  if (min != null && max != null)
                    _WaterbodyFact(
                      icon: Icons.vertical_align_bottom,
                      label: l10n.depthDeepest,
                      value:
                          '${format.length(min, fractionDigits: 0)} – '
                          '${format.length(max, fractionDigits: 0)}',
                    ),
                  if (current != null) ...[
                    _WaterbodyFact(
                      icon: Icons.thermostat_outlined,
                      label: l10n.waterbodyAirTemperature,
                      value: format.temperature(current.airTemperatureK),
                    ),
                    _WaterbodyFact(
                      icon: Icons.air,
                      label: l10n.waterbodyWind,
                      value: format.speed(current.windSpeed),
                    ),
                    if (sky != null)
                      _WaterbodyFact(
                        icon: sky.icon(night: isNight(current.symbol)),
                        label: sky.label(l10n),
                        value: sky.label(l10n),
                      ),
                  ],
                ];
                return Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    for (final fact in facts)
                      SizedBox(
                        width: (constraints.maxWidth - 10) / 2,
                        child: fact,
                      ),
                  ],
                );
              },
            ),
            if (depths.mode != DepthMode.none)
              Chip(
                avatar: Icon(_modeIcon(depths.mode), size: 18),
                label: Text(_modeLabel(depths.mode, l10n)),
              ),
            // Bite forecast tab: each fish with its own index (ADR-0013).
            const SizedBox(height: 12),
            HybridForecastPanel(
              waterbodyId: summary.id,
              latitude: section?.latitude ?? details?.centroidLatitude,
              longitude: section?.longitude,
              astronomyLongitude: details?.centroidLongitude,
              meanDepthM: depths.meanDepthM,
              waterTemperatureK: waterTemperatureK,
              weather: weather,
            ),
            if (waterTemperatureK == null && estimatedTemperatureK != null)
              Text(
                '${l10n.surfaceTemperatureEstimateNote}\n'
                '${format.temperature(estimate!.lowerK)} – '
                '${format.temperature(estimate.upperK)}\n'
                '${estimate.date} · ${estimate.sourceCredits}',
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 4),
            if (details?.source == 'osm-rivers') ...[
              const SizedBox(height: 8),
              Text(
                '© OpenStreetMap contributors · ODbL 1.0',
                style: theme.textTheme.bodySmall,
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
            if (depths.mode == DepthMode.none)
              Container(
                key: const ValueKey('missing-measured-depths'),
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color:
                      theme.extension<AppColors>()?.warning ??
                      theme.colorScheme.tertiary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 20,
                      color:
                          theme.extension<AppColors>()?.onStatus ??
                          theme.colorScheme.onTertiary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.depthModeNone,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color:
                              theme.extension<AppColors>()?.onStatus ??
                              theme.colorScheme.onTertiary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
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

  /// Rounded to 5 minutes: the start is only approximate.
  static String _duration(double seconds, AppLocalizations l10n) {
    final minutes = math.max(5, ((seconds / 60) / 5).round() * 5);
    return minutes < 60
        ? l10n.durationMinutes('$minutes')
        : l10n.durationHoursMinutes('${minutes ~/ 60}', '${minutes % 60}');
  }

  static String _kindLabel(WaterbodyKind kind, AppLocalizations l10n) =>
      switch (kind) {
        WaterbodyKind.river => l10n.waterbodyKindRiver,
        WaterbodyKind.lake => l10n.waterbodyKindLake,
        WaterbodyKind.reservoir => l10n.waterbodyKindReservoir,
        WaterbodyKind.regulatedLake => l10n.waterbodyKindRegulatedLake,
      };

  static IconData _modeIcon(DepthMode mode) => switch (mode) {
    DepthMode.measured => Icons.layers,
    DepthMode.general => Icons.straighten,
    DepthMode.none => Icons.layers_clear,
  };
}

class _WaterbodyFact extends StatelessWidget {
  const new({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: label,
      child: Semantics(
        label: '$label: $value',
        child: Container(
          constraints: const BoxConstraints(minHeight: 42),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
