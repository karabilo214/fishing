import 'package:fishtactix/core/widgets/explanation_button.dart';
import 'package:fishtactix/features/trips/domain/trip_arrival_calculator.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

String tripDurationText(AppLocalizations l10n, int seconds) =>
    l10n.tripDurationValue(
      seconds ~/ 86400,
      seconds ~/ 3600 % 24,
      seconds ~/ 60 % 60,
      seconds % 60,
    );

class TripPlanningForm extends StatelessWidget {
  const new({
    required this.draft,
    required this.onChooseOriginOnMap,
    required this.onChooseDestinationOnMap,
    required this.onChooseDepartureDate,
    required this.onChooseStayPeriod,
    required this.onChooseTravelDuration,
    required this.onClearTravelDuration,
    this.onSearchOrigin,
    this.onSearchDestination,
    this.onRetryOriginTimezone,
    this.onRetryDestinationTimezone,
    this.resolvingPlace = false,
    this.onOpenRoute,
    this.road,
    this.arrival,
    this.forecast,
    super.key,
  });
  final TripDraft draft;
  final VoidCallback? onSearchOrigin;
  final VoidCallback? onSearchDestination;
  final VoidCallback? onRetryOriginTimezone;
  final VoidCallback? onRetryDestinationTimezone;
  final bool resolvingPlace;
  final VoidCallback onChooseOriginOnMap;
  final VoidCallback onChooseDestinationOnMap;
  final VoidCallback onChooseDepartureDate;
  final VoidCallback onChooseStayPeriod;
  final VoidCallback onChooseTravelDuration;
  final VoidCallback onClearTravelDuration;
  final VoidCallback? onOpenRoute;
  final TripRoadEstimate? road;
  final TripArrivalDates? arrival;
  final Widget? forecast;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
    Widget place(
      String title,
      TripPlace? value,
      VoidCallback choose,
      VoidCallback? search,
      VoidCallback? retry,
    ) => section(title, [
      if (value != null) ...[
        Text(
          [
            value.label ?? l.tripMapPointSelected,
            if (value.timezoneId != null) value.timezoneId!,
          ].join(' · '),
        ),
        const SizedBox(height: 8),
      ],
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: resolvingPlace ? null : choose,
              icon: const Icon(Icons.map_outlined),
              label: Text(l.tripChooseOnMap),
            ),
          ),
          if (search != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: resolvingPlace ? null : search,
                icon: const Icon(Icons.search),
                label: Text(l.tripSearchPlaces),
              ),
            ),
          ],
        ],
      ),
      if (value != null && value.timezoneId == null && retry != null)
        TextButton(
          onPressed: resolvingPlace ? null : retry,
          child: Text(l.tripRetryTimezone),
        ),
    ]);
    final computedArrival =
        TripArrivalCalculator.calculate(draft, road: road) ?? arrival;
    final dates = computedArrival?.destinationDates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (resolvingPlace) ...[
          const LinearProgressIndicator(),
          Text(l.tripResolvingPlace),
        ],
        place(
          l.tripOrigin,
          draft.origin,
          onChooseOriginOnMap,
          onSearchOrigin,
          onRetryOriginTimezone,
        ),
        place(
          l.tripDestination,
          draft.destination,
          onChooseDestinationOnMap,
          onSearchDestination,
          onRetryDestinationTimezone,
        ),
        section(l.tripDepartureDate, [
          if (draft.departureDate != null) Text(draft.departureDate!.iso),
          OutlinedButton(
            onPressed: onChooseDepartureDate,
            child: Text(l.tripChooseDate),
          ),
        ]),
        section(l.tripPlannedDuration, [
          if (draft.plannedTravelSeconds != null)
            Text(tripDurationText(l, draft.plannedTravelSeconds!)),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onChooseTravelDuration,
                  child: Text(l.tripChooseDuration),
                ),
              ),
              if (draft.plannedTravelSeconds != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: TextButton(
                    onPressed: onClearTravelDuration,
                    child: Text(l.tripClearDuration),
                  ),
                ),
              ],
            ],
          ),
        ]),
        if (onOpenRoute != null)
          OutlinedButton.icon(
            onPressed: onOpenRoute,
            icon: const Icon(Icons.route_outlined),
            label: Text(l.tripOpenRoute),
          ),
        if (road?.status == TripRoadStatus.available)
          section(l.tripRoadEta, [
            Text(tripDurationText(l, road!.durationSeconds!.round())),
          ]),
        if (dates != null)
          section(l.tripArrivalDates, [
            Text('${dates.start.iso} – ${dates.lastDate.iso}'),
            Align(
              alignment: Alignment.centerRight,
              child: ExplanationButton(
                title: l.tripArrivalDates,
                message: computedArrival!.basis == TripArrivalBasis.manual
                    ? l.tripArrivalManual
                    : l.tripArrivalRoad,
              ),
            ),
          ]),
        section(l.tripStayPeriod, [
          if (draft.stayPeriod != null)
            Text(
              '${draft.stayPeriod!.start.iso} – '
              '${draft.stayPeriod!.lastDate.iso}',
            ),
          OutlinedButton(
            onPressed: onChooseStayPeriod,
            child: Text(l.tripChooseStay),
          ),
        ]),
        ?forecast,
      ],
    );
  }
}
