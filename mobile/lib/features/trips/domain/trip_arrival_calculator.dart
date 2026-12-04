import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Calculates from local intent without fetching road or weather observations.
class TripArrivalCalculator {
  static bool _initialized = false;

  static TripArrivalDates? calculate(
    TripDraft draft, {
    TripRoadEstimate? road,
  }) {
    final date = draft.departureDate;
    final origin = draft.origin?.timezoneId;
    final destination = draft.destination?.timezoneId;
    final seconds =
        draft.plannedTravelSeconds ??
        (road?.status == TripRoadStatus.available
            ? road!.durationSeconds!.round()
            : null);
    if (date == null ||
        origin == null ||
        destination == null ||
        seconds == null) {
      return null;
    }
    if (!_initialized) {
      tzdata.initializeTimeZones();
      _initialized = true;
    }
    try {
      final from = tz.getLocation(origin);
      final to = tz.getLocation(destination);
      final day = tz.TZDateTime(from, date.year, date.month, date.day);
      final next = tz.TZDateTime(from, date.year, date.month, date.day + 1);
      // A skipped calendar day cannot provide a departure interval.
      if (day.year != date.year ||
          day.month != date.month ||
          day.day != date.day ||
          !day.isBefore(next)) {
        return null;
      }
      final duration = Duration(seconds: seconds);
      final earliest = day.toUtc().add(duration);
      final latest = next.toUtc().add(duration);
      final first = tz.TZDateTime.from(earliest, to);
      final last = tz.TZDateTime.from(
        latest.subtract(const Duration(microseconds: 1)),
        to,
      );
      return TripArrivalDates(
        status: TripArrivalStatus.available,
        basis: draft.plannedTravelSeconds != null
            ? TripArrivalBasis.manual
            : TripArrivalBasis.roadOnly,
        earliestAt: earliest,
        latestExclusiveAt: latest,
        destinationDates: TripLocalDateRange(
          start: TripLocalDate(first.year, first.month, first.day),
          endExclusive: TripLocalDate(
            last.year,
            last.month,
            last.day,
          ).addDays(1),
        ),
      );
    } on Object {
      // Unknown zones and out-of-range plans stay unknown, never phone-local.
      return null;
    }
  }
}
