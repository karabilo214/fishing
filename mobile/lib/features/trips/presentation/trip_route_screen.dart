import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/trips/data/trip_preview_repository.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_preview.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/features/trips/presentation/trip_forecast_view.dart';
import 'package:fishtactix/features/trips/presentation/trip_place_credits.dart';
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
                    final dates = preview?.arrival.destinationDates;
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
                    String placeLabel(TripPlace? value) =>
                        value?.label ??
                        (value == null
                            ? l.tripPlaceUnknown
                            : l.tripMapPointSelected);
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text(
                          'A · ${l.tripOrigin}: '
                          '${placeLabel(draft.origin)}',
                        ),
                        Text(
                          'B · ${l.tripDestination}: '
                          '${placeLabel(draft.destination)}',
                        ),
                        if (draft.origin == null || draft.destination == null)
                          Text(l.tripRouteMissingPoints),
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
                        Text(l.tripRouteAccessUnknown),
                        if (incompatible) Text(l.tripRouteRefreshRequired),
                        if (road?.geometry == null)
                          Text(l.tripRouteGeometryUnavailable),
                        FilledButton.icon(
                          onPressed: _refreshing ? null : () => _refresh(draft),
                          icon: const Icon(Icons.refresh),
                          label: Text(l.tripRefreshFacts),
                        ),
                        if (_refreshing) const LinearProgressIndicator(),
                        heading(l.tripRoadEta),
                        Text(switch (road?.status) {
                          TripRoadStatus.available => tripDurationText(
                            l,
                            road!.durationSeconds!.round(),
                          ),
                          TripRoadStatus.noRoute => l.tripRoadNoRoute,
                          _ => l.tripRoadUnavailable,
                        }),
                        if (road?.status == TripRoadStatus.available)
                          Text(
                            '${l.tripRouteDistance}: '
                            '${format?.distance(road!.distanceM) ?? l.noData}',
                          ),
                        if (road != null) ...[
                          if (road.fetchedAt != null)
                            Text(
                              l.tripForecastCollected(
                                DateFormat.yMMMd(l.localeName)
                                    .add_Hms()
                                    .format(road.fetchedAt!.toUtc()),
                              ),
                            ),
                          TripPlaceCredits.source(
                            sourceId: road.provider,
                            attribution: road.attribution,
                          ),
                          if (road.usage case final TripRouteUsage usage) ...[
                            Text(
                              usage.credits == null
                                  ? l.tripRouteCreditsUnknown
                                  : l.tripRouteCredits(
                                      NumberFormat.decimalPattern(l.localeName)
                                          .format(usage.credits),
                                    ),
                            ),
                            if (usage.chargeStatus == 'conservative')
                              Text(l.tripRouteCreditsConservative),
                            if (usage.chargeStatus == 'unknown' &&
                                usage.credits != null)
                              Text(l.tripRouteCreditsUnknown),
                            Text(
                              usage.budgetPolicy == 'proxy'
                                  ? l.tripRouteProxyPolicy
                                  : l.tripRouteSoftBudget,
                            ),
                          ],
                        ],
                        heading(l.tripPlannedDuration),
                        Text(
                          draft.plannedTravelSeconds == null
                              ? l.tripUnknown
                              : tripDurationText(
                                  l,
                                  draft.plannedTravelSeconds!,
                                ),
                        ),
                        heading(l.tripArrivalDates),
                        Text(
                          dates == null
                              ? l.tripArrivalUnknown
                              : '${date(dates.start)} – '
                                    '${date(dates.lastDate)}',
                        ),
                        if (dates != null)
                          Text(
                            preview!.arrival.basis == TripArrivalBasis.manual
                                ? l.tripArrivalManual
                                : l.tripArrivalRoad,
                          ),
                        if (draft.destination?.timezoneId
                            case final String timezone)
                          Text(l.tripTimezone(timezone))
                        else
                          Text(l.tripTimezoneUnknown),
                        const SizedBox(height: 16),
                        TripForecastView(preview: preview),
                      ],
                    );
                  },
                ),
    );
  }
}
