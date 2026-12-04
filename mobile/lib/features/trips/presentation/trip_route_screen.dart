import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/core/widgets/available_text.dart';
import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/features/trips/data/trip_preview_repository.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_arrival_calculator.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_preview.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/features/trips/presentation/trip_forecast_view.dart';
import 'package:fishtactix/features/trips/presentation/trip_planning_form.dart';
import 'package:fishtactix/features/trips/presentation/trip_route_map.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// An objective route view; opening it only subscribes to local observations.
class TripRouteScreen extends ConsumerStatefulWidget {
  const new({required this.draftId, this.mapBuilder, super.key});
  final String draftId;
  final TripRouteMapBuilder? mapBuilder;
  @override
  ConsumerState<TripRouteScreen> createState() => _TripRouteScreenState();
}

class _TripRouteScreenState extends ConsumerState<TripRouteScreen> {
  bool _refreshing = false;
  Future<void> _refresh(TripDraft draft) async {
    setState(() => _refreshing = true);
    try {
      await ref.read(tripPreviewRepositoryProvider).refresh(draft);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).tripRefreshError),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final owner = ref.watch(tripOwnerProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.tripRouteTitle)),
      body: owner == null
          ? Center(child: Text(l.tripNotFound))
          : ref
                .watch(tripDraftProvider((ownerId: owner, id: widget.draftId)))
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(child: Text(l.tripNotFound)),
                  data: (draft) {
                    if (draft == null) {
                      return Center(child: Text(l.tripNotFound));
                    }
                    final saved = ref
                        .watch(tripPreviewProvider(draft))
                        .asData
                        ?.value;
                    final road = saved?.road.supportsPlanningMap == true
                        ? saved!.road
                        : null;
                    final incompatible =
                        saved != null &&
                        !saved.road.supportsPlanningMap &&
                        (saved.road.status == TripRoadStatus.available ||
                            saved.road.provider != null);
                    // Keep incompatible road-derived dates off this map.
                    // Manual plans and explicit stay facts remain available.
                    final preview = saved == null
                        ? null
                        : road != null ||
                              saved.arrival.basis == TripArrivalBasis.manual
                        ? saved
                        : TripPreview(
                            road: saved.road,
                            arrival: TripArrivalDates(
                              status: TripArrivalStatus.unavailable,
                            ),
                            stayForecast: saved.stayForecast,
                            afterArrivalForecast: null,
                            uncertainUntilAt: null,
                          );
                    final units = ref.watch(displayUnitsProvider).value;
                    final format = units == null
                        ? null
                        : MeasurementFormatter(units: units, l10n: l);
                    final data = TripRouteMapData(
                      origin: draft.origin?.point,
                      destination: draft.destination?.point,
                      geometry: road?.geometry,
                    );
                    final arrival =
                        TripArrivalCalculator.calculate(draft, road: road) ??
                        preview?.arrival;
                    final dates = arrival?.destinationDates;
                    String date(TripLocalDate value) =>
                        DateFormat.yMMMd(l.localeName)
                            .format(value.calendarValue);
                    Widget heading(String text) => Padding(
                      padding: const EdgeInsets.only(top: 16, bottom: 8),
                      child: Text(
                        text,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    );
                    String placeLabel(TripPlace value) => [
                      if (value.label != null) value.label!,
                      if (value.timezoneId != null) value.timezoneId!,
                    ].join(' · ');
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (draft.origin != null)
                          Text(
                            'A · ${l.tripOrigin}: ${placeLabel(draft.origin!)}',
                          ),
                        if (draft.destination != null)
                          Text(
                            'B · ${l.tripDestination}: '
                            '${placeLabel(draft.destination!)}',
                          ),
                        if (draft.origin != null || draft.destination != null)
                          SizedBox(
                            height: 300,
                            child:
                                widget.mapBuilder?.call(context, data) ??
                                TripRouteMap(
                                  key: ValueKey((draft.factContextKey, saved)),
                                  data: data,
                                ),
                          ),
                        if (incompatible) Text(l.tripRouteRefreshRequired),
                        FilledButton.icon(
                          onPressed: _refreshing ? null : () => _refresh(draft),
                          icon: const Icon(Icons.refresh),
                          label: Text(l.tripRefreshFacts),
                        ),
                        if (_refreshing) const LinearProgressIndicator(),
                        if (road?.status == TripRoadStatus.available) ...[
                          heading(l.tripRoadEta),
                          Text(
                            tripDurationText(l, road!.durationSeconds!.round()),
                          ),
                          AvailableText(
                            '${l.tripRouteDistance}: '
                            '${format?.distance(road.distanceM) ?? l.noData}',
                          ),
                          if (road.usage case final TripRouteUsage usage)
                            ExplanationButton(
                              title: l.tripRoadEta,
                              message: [
                                if (usage.credits != null)
                                  l.tripRouteCredits(
                                    NumberFormat.decimalPattern(l.localeName)
                                        .format(usage.credits),
                                  ),
                                if (usage.budgetPolicy == 'proxy')
                                  l.tripRouteProxyPolicy
                                else
                                  l.tripRouteSoftBudget,
                                if (usage.chargeStatus == 'conservative')
                                  l.tripRouteCreditsConservative,
                              ].join('\n\n'),
                            ),
                        ],
                        if (draft.plannedTravelSeconds != null) ...[
                          heading(l.tripPlannedDuration),
                          Text(
                            tripDurationText(l, draft.plannedTravelSeconds!),
                          ),
                        ],
                        if (dates != null) ...[
                          heading(l.tripArrivalDates),
                          Text(
                            '${date(dates.start)} – ${date(dates.lastDate)}',
                          ),
                          ExplanationButton(
                            title: l.tripArrivalDates,
                            message: arrival!.basis == TripArrivalBasis.manual
                                ? l.tripArrivalManual
                                : l.tripArrivalRoad,
                          ),
                        ],
                        const SizedBox(height: 16),
                        TripForecastView(preview: preview),
                      ],
                    );
                  },
                ),
    );
  }
}
