import 'dart:math' as math;

import 'package:fishtactix/core/theme/app_colors.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/features/bite_index/data/activity_weather_repository.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_session_entry.dart';
import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/hydrology/data/surface_temperature_repository.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/recommendations/presentation/recommendations_section.dart';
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
    this.selectedPoint,
    this.favorite,
    this.onToggleFavorite,
    this.onOpenDetails,
    this.expanded = false,
    this.weatherSavedAt,
    this.travelSavedAt,
    this.depthGridPending = false,
    this.depthGridAttribution,
    this.depthGridEstimated = false,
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
  final RiverSection? selectedPoint;

  /// Null hides the star (no owner yet).
  final bool? favorite;
  final VoidCallback? onToggleFavorite;
  final VoidCallback? onOpenDetails;
  final bool expanded;
  final DateTime? weatherSavedAt;
  final DateTime? travelSavedAt;

  /// The on-demand depth grid is being computed; nothing is shown otherwise
  /// (no data means nothing extra on the card).
  final bool depthGridPending;
  final String? depthGridAttribution;
  final bool depthGridEstimated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final min = depths.deepestMinM;
    final max = depths.deepestMaxM;
    final mean = depths.meanDepthM;
    final saved = savedAt;
    final depthAttributions = depths.attributions
        .where((credit) => !credit.contains('OpenStreetMap'))
        .toList();
    final now = ref.watch(activityClockProvider).value ?? DateTime.now();
    final selected = section;
    final chosen = selectedPoint ?? section;
    final sessionActions = Padding(
      key: const ValueKey('waterbody-session-actions'),
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: FishingSessionEntry(
        initialInput: FishingStartInput(
          placeName: summary.name,
          waterbodyId: summary.id,
          point: chosen == null
              ? null
              : GridPoint.rounded(chosen.latitude, chosen.longitude),
          section: section == null
              ? null
              : GridPoint.rounded(section!.latitude, section!.longitude),
        ),
      ),
    );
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
    final freezing = displayedTemperatureK != null
        ? displayedTemperatureK < 273.15
        : estimate?.freezingPossibleAt(now) == true;
    final waterTemperature = freezing && displayedTemperatureK == null
        ? l10n.waterIcePossible
        : displayedTemperatureK == null
        ? '—'
        : waterTemperatureK != null
        ? format.temperature(waterTemperatureK)
        : '≈ ${format.temperature(estimatedTemperatureK)}';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        summary.localizedName(l10n.localeName) ??
                            l10n.mapUnnamedWaterbody,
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
                    if (onOpenDetails != null)
                      Semantics(
                        key: const ValueKey('open-waterbody-details'),
                        label: l10n.waterbodyOpenDetails,
                        button: true,
                        enabled: true,
                        onTap: onOpenDetails,
                        excludeSemantics: true,
                        child: IconButton(
                          tooltip: l10n.waterbodyOpenDetails,
                          onPressed: onOpenDetails,
                          icon: const Icon(Icons.open_in_full),
                        ),
                      ),
                    if (!expanded)
                      IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        icon: const Icon(Icons.close),
                        onPressed: onClose,
                      ),
                  ],
                ),
                if (depthGridEstimated)
                  Text(l10n.depthEstimate, style: theme.textTheme.bodySmall),
                if (depthGridAttribution case final String credit)
                  Text(
                    l10n.depthSources(credit),
                    style: theme.textTheme.bodySmall,
                  ),
                if (expanded && depthGridPending)
                  Padding(
                    key: const ValueKey('depth-grid-pending'),
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            l10n.depthGridPreparing,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (expanded && saved != null)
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
                    final direction = current?.windDirectionDeg;
                    final windDirection = direction == null
                        ? ''
                        : windDirectionLabel(direction, l10n);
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
                      if (details case final WaterbodyDetails d when expanded)
                        _WaterbodyFact(
                          showLabel: expanded,
                          icon: Icons.water_outlined,
                          label: _kindLabel(d.kind, l10n),
                          value: d.kind == WaterbodyKind.river
                              ? l10n.waterbodyRiverSection
                              : format.area(d.areaM2),
                        ),
                      if (expanded && details == null)
                        _WaterbodyFact(
                          showLabel: expanded,
                          icon: Icons.water_outlined,
                          label: l10n.waterbodyKindUnknown,
                          value: l10n.waterbodyKindUnknown,
                        ),
                      if (expanded && distanceM == null)
                        _WaterbodyFact(
                          showLabel: expanded,
                          icon: Icons.near_me_outlined,
                          label: expanded
                              ? l10n.unitDistance
                              : l10n.mapMyLocation,
                          value: l10n.waterbodyDataUnknown,
                        ),
                      if (distanceM case final double m when expanded)
                        _WaterbodyFact(
                          showLabel: expanded,
                          icon: Icons.near_me_outlined,
                          label: expanded
                              ? l10n.unitDistance
                              : l10n.mapMyLocation,
                          value: m < nearM
                              ? l10n.waterbodyNearYou
                              : '≈ $distance',
                        ),
                      if (travel case final TravelEstimate t when expanded)
                        _WaterbodyFact(
                          showLabel: expanded,
                          icon: Icons.directions_car_outlined,
                          label: expanded || t.found
                              ? l10n.waterbodyCarTravel
                              : l10n.waterbodyNoRoad,
                          value: t.found
                              ? '${_duration(t.durationS!, l10n)} · '
                                    '$routeDistance'
                              : l10n.waterbodyNoRoad,
                        ),
                      if (expanded && travel == null)
                        _WaterbodyFact(
                          showLabel: expanded,
                          icon: Icons.directions_car_outlined,
                          label: l10n.waterbodyCarTravel,
                          value: l10n.waterbodyTravelUnknown,
                        ),
                      _WaterbodyFact(
                        showLabel: expanded,
                        icon: freezing
                            ? Icons.ac_unit
                            : Icons.water_drop_outlined,
                        showWhenUnavailable: true,
                        label: l10n.surfaceWaterTemperature,
                        value: waterTemperature,
                      ),
                      if (expanded && mean != null)
                        _WaterbodyFact(
                          showLabel: expanded,
                          icon: Icons.height,
                          label: l10n.depthMean,
                          value: depths.meanDepthModelled
                              ? '≈ ${format.length(mean)} '
                                    '(${l10n.depthEstimate})'
                              : format.length(mean),
                        ),
                      if (expanded && min != null && max != null)
                        _WaterbodyFact(
                          showLabel: expanded,
                          icon: Icons.vertical_align_bottom,
                          label: l10n.depthDeepest,
                          value:
                              '${format.length(min, fractionDigits: 0)} – '
                              '${format.length(max, fractionDigits: 0)}',
                        ),
                      _WaterbodyFact(
                        showLabel: expanded,
                        icon: Icons.air,
                        direction: direction,
                        label: l10n.waterbodyWind,
                        value: [
                          format.speed(current?.windSpeed),
                          if (windDirection.isNotEmpty) windDirection,
                        ].join(' · '),
                      ),
                      if (expanded && current == null)
                        _WaterbodyFact(
                          showLabel: expanded,
                          icon: Icons.cloud_off_outlined,
                          label: l10n.weatherTitle,
                          value: l10n.waterbodyWeatherUnknown,
                        ),
                      if (current != null) ...[
                        if (expanded)
                          _WaterbodyFact(
                            showLabel: expanded,
                            icon: Icons.speed,
                            label: l10n.weatherPressure,
                            value: format.pressure(current.pressurePa),
                          ),
                        if (expanded)
                          _WaterbodyFact(
                            showLabel: expanded,
                            icon: Icons.thermostat_outlined,
                            label: l10n.waterbodyAirTemperature,
                            value: format.temperature(current.airTemperatureK),
                          ),
                        if (expanded && sky != null)
                          _WaterbodyFact(
                            showLabel: expanded,
                            icon: sky.icon(night: isNight(current.symbol)),
                            label: sky.label(l10n),
                            value: sky.label(l10n),
                          ),
                      ],
                    ];
                    final textScale = MediaQuery.textScalerOf(context).scale(1);
                    final minWidth = (expanded ? 240 : 160) * textScale;
                    final columns = constraints.maxWidth >= minWidth * 2 + 10
                        ? 2
                        : 1;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      children: [
                        for (final fact in facts)
                          SizedBox(
                            width:
                                (constraints.maxWidth - (columns - 1) * 10) /
                                columns,
                            child: fact,
                          ),
                      ],
                    );
                  },
                ),
                if (!expanded) sessionActions,
                if (expanded && weatherSavedAt != null)
                  Text(
                    l10n.waterbodyWeatherSavedAt(_date(weatherSavedAt!, l10n)),
                    style: theme.textTheme.bodySmall,
                  ),
                if (expanded && weather != null) ...[
                  Text(
                    l10n.weatherUpdated(_date(weather!.updatedAt, l10n)),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                if (expanded && travelSavedAt != null)
                  Text(
                    l10n.waterbodyTravelSavedAt(_date(travelSavedAt!, l10n)),
                    style: theme.textTheme.bodySmall,
                  ),
                if (expanded && travel?.attribution != null)
                  Text(travel!.attribution!, style: theme.textTheme.bodySmall),
                if (expanded && depths.mode != DepthMode.none)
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
                  weather:
                      weatherSavedAt == null ||
                          ActivityWeatherRepository.isFresh(
                            weatherSavedAt!,
                            now,
                          )
                      ? weather
                      : null,
                  showHistory: expanded,
                  afterIndex: expanded ? sessionActions : null,
                ),
                const SizedBox(height: 4),
                if (expanded && depthAttributions.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    l10n.depthSources(depthAttributions.join(', ')),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                if (expanded || depths.mode != DepthMode.none) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          l10n.mapNotForNavigation,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (expanded && depths.mode == DepthMode.none)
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
        ),
        if (!expanded)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: RecommendationsSection(
              waterbodies: [
                SuggestedWaterbody(
                  id: summary.id,
                  name: summary.name,
                  names: summary.names,
                  kind: switch (details?.kind) {
                    WaterbodyKind.lake => 'lake',
                    WaterbodyKind.river => 'river',
                    WaterbodyKind.reservoir => 'reservoir',
                    WaterbodyKind.regulatedLake => 'regulated_lake',
                    _ => null,
                  },
                  areaM2: details?.areaM2,
                  latitude: details?.centroidLatitude,
                  longitude: details?.centroidLongitude,
                  distanceM: null,
                  favorite: false,
                ),
              ],
              selectedPoint: selectedPoint ?? section,
            ),
          ),
      ],
    );
  }

  static String _date(DateTime date, AppLocalizations l10n) =>
      DateFormat.yMMMd(l10n.localeName).add_Hm().format(date.toLocal());

  static String _modeLabel(DepthMode mode, AppLocalizations l10n) =>
      switch (mode) {
        DepthMode.measured => l10n.depthModeMeasured,
        DepthMode.general => l10n.depthModeGeneral,
        DepthMode.none => l10n.depthModeNone,
      };

  /// Rounded to 5 minutes: the start is only approximate.
  static String _duration(double seconds, AppLocalizations l10n) {
    if (seconds == 0) return l10n.durationMinutes('0');
    final minutes = math.max(5, ((seconds / 60) / 5).round() * 5);
    return minutes < 60
        ? l10n.durationMinutes('$minutes')
        : l10n.durationHoursMinutes('${minutes ~/ 60}', '${minutes % 60}');
  }

  static String _kindLabel(WaterbodyKind kind, AppLocalizations l10n) =>
      switch (kind) {
        WaterbodyKind.unknown => l10n.waterbodyKindUnknown,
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
  const new({
    required this.icon,
    required this.label,
    required this.value,
    this.showLabel = false,
    this.showWhenUnavailable = false,
    this.direction,
  });
  final IconData icon;
  final String label;
  final String value;
  final bool showLabel;
  final bool showWhenUnavailable;
  final double? direction;
  @override
  Widget build(BuildContext context) {
    if (!showWhenUnavailable && !hasDisplayValue(context, value)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Tooltip(
      message: label,
      child: Semantics(
        label: '$label: $value',
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              if (direction != null)
                Transform.rotate(
                  key: const ValueKey('waterbody-wind-direction'),
                  angle: (direction! + 180) * math.pi / 180,
                  child: Icon(
                    Icons.north,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                )
              else
                Icon(icon, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showLabel)
                      Text(label, style: theme.textTheme.labelSmall),
                    Text(
                      value,
                      maxLines: showLabel ? null : 2,
                      overflow: showLabel
                          ? TextOverflow.visible
                          : TextOverflow.ellipsis,
                      style: showLabel
                          ? theme.textTheme.bodyMedium
                          : theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
