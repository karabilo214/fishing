import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:fishtactix/features/trips/presentation/trip_place_credits.dart';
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
      Text(
        value?.label ??
            (value == null ? l.tripPlaceUnknown : l.tripMapPointSelected),
      ),
      Text(
        value?.timezoneId == null
            ? l.tripTimezoneUnknown
            : l.tripTimezone(value!.timezoneId!),
      ),
      if (value != null && value.attribution != null)
        TripPlaceCredits(place: value),
      OutlinedButton.icon(
        onPressed: resolvingPlace ? null : choose,
        icon: const Icon(Icons.map_outlined),
        label: Text(l.tripChooseOnMap),
      ),
      if (search != null)
        OutlinedButton.icon(
          onPressed: resolvingPlace ? null : search,
          icon: const Icon(Icons.search),
          label: Text(l.tripSearchPlaces),
        )
      else
        Text(l.tripSearchUnavailable),
      if (value != null && value.timezoneId == null && retry != null)
        TextButton(
          onPressed: resolvingPlace ? null : retry,
          child: Text(l.tripRetryTimezone),
        ),
    ]);
    final dates = arrival?.destinationDates;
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
          Text(draft.departureDate?.iso ?? l.tripUnknown),
          Text(l.tripDateOnlyNotice),
          OutlinedButton(
            onPressed: onChooseDepartureDate,
            child: Text(l.tripChooseDate),
          ),
        ]),
        section(l.tripPlannedDuration, [
          Text(
            draft.plannedTravelSeconds == null
                ? l.tripUnknown
                : tripDurationText(l, draft.plannedTravelSeconds!),
          ),
          OutlinedButton(
            onPressed: onChooseTravelDuration,
            child: Text(l.tripChooseDuration),
          ),
          if (draft.plannedTravelSeconds != null)
            TextButton(
              onPressed: onClearTravelDuration,
              child: Text(l.tripClearDuration),
            ),
        ]),
        if (onOpenRoute != null)
          OutlinedButton.icon(
            onPressed: onOpenRoute,
            icon: const Icon(Icons.route_outlined),
            label: Text(l.tripOpenRoute),
          ),
        section(l.tripRoadEta, [
          Text(switch (road?.status) {
            TripRoadStatus.available => tripDurationText(
              l,
              road!.durationSeconds!.round(),
            ),
            TripRoadStatus.noRoute => l.tripRoadNoRoute,
            _ => l.tripRoadUnavailable,
          }),
          if (road?.attribution case final String credits) Text(credits),
        ]),
        section(l.tripArrivalDates, [
          Text(
            dates == null
                ? l.tripArrivalUnknown
                : '${dates.start.iso} – ${dates.lastDate.iso}',
          ),
          if (dates != null)
            Text(
              arrival!.basis == TripArrivalBasis.manual
                  ? l.tripArrivalManual
                  : l.tripArrivalRoad,
            ),
        ]),
        section(l.tripStayPeriod, [
          Text(
            draft.stayPeriod == null
                ? l.tripUnknown
                : '${draft.stayPeriod!.start.iso} – '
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
