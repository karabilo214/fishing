import 'dart:math' as math;

import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/features/weather/presentation/weather_labels.dart';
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
    this.details,
    this.distanceM,
    this.weather,
    this.travel,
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

  /// Null hides the star (no owner yet).
  final bool? favorite;
  final VoidCallback? onToggleFavorite;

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
            if (details case final WaterbodyDetails d)
              Text(
                '${_kindLabel(d.kind, l10n)} · ${format.area(d.areaM2)}',
                style: theme.textTheme.bodyMedium,
              ),
            if (distanceM case final double m)
              Text(
                // The position is only approximate (~1 km).
                m < nearM
                    ? l10n.waterbodyNearYou
                    : l10n.waterbodyDistanceFromYou(
                        format.distance(m, fractionDigits: m >= 10000 ? 0 : 1),
                      ),
                style: theme.textTheme.bodyMedium,
              ),
            if (travel case final TravelEstimate t)
              Text(
                t.found
                    ? l10n.waterbodyDriveTime(
                        _duration(t.durationS!, l10n),
                        format.distance(
                          t.distanceM,
                          fractionDigits: t.distanceM! >= 10000 ? 0 : 1,
                        ),
                      )
                    : l10n.waterbodyNoRoad,
                style: theme.textTheme.bodyMedium,
              ),
            // Bite forecast tab: each fish with its own index (ADR-0013).
            const SizedBox(height: 12),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(l10n.activityExperimental),
              children: [
                HybridForecastPanel(
                  waterbodyId: summary.id,
                  latitude: details?.centroidLatitude,
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (weather case ForecastFacts(
              :final WeatherNow current,
              :final attribution,
              :final updatedAt,
            )) ...[
              const SizedBox(height: 8),
              _WeatherLine(
                now: current,
                attribution: attribution,
                updatedAt: updatedAt,
                format: format,
              ),
            ],
            const SizedBox(height: 4),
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

  /// Rounded to 5 minutes: the start is only approximate.
  static String _duration(double seconds, AppLocalizations l10n) {
    final minutes = math.max(5, ((seconds / 60) / 5).round() * 5);
    return minutes < 60
        ? l10n.durationMinutes('$minutes')
        : l10n.durationHoursMinutes('${minutes ~/ 60}', '${minutes % 60}');
  }

  static String _kindLabel(WaterbodyKind kind, AppLocalizations l10n) =>
      switch (kind) {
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

class _WeatherLine extends StatelessWidget {
  const new({
    required this.now,
    required this.attribution,
    required this.updatedAt,
    required this.format,
  });

  final WeatherNow now;
  final String attribution;
  final DateTime updatedAt;
  final MeasurementFormatter format;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final sky = skyOf(now.symbol);
    final time = DateFormat.Hm(Localizations.localeOf(context).toLanguageTag())
        .format(updatedAt.toLocal());
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.thermostat, size: 20),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.waterbodyWeatherLine(
                  format.temperature(now.airTemperatureK),
                  format.speed(now.windSpeed),
                ),
                style: theme.textTheme.bodyLarge,
              ),
              if (sky != null) Text(sky.label(l10n)),
              Text(
                '$attribution · ${l10n.weatherUpdated(time)}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
