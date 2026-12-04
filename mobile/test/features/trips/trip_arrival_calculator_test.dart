import 'package:fishtactix/features/trips/domain/trip_arrival_calculator.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:flutter_test/flutter_test.dart';

TripDraft plan(
  String date, {
  String? origin = 'Europe/Berlin',
  String? destination = 'Europe/Helsinki',
  int? seconds = 3600,
}) => TripDraft(
  id: '34f84144-329b-4ef7-9ac4-85cc498ba331',
  ownerId: 'guest',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  origin: TripPlace(point: TripGeoPoint(50, 10), timezoneId: origin),
  destination: TripPlace(point: TripGeoPoint(61, 25), timezoneId: destination),
  departureDate: TripLocalDate.parse(date),
  plannedTravelSeconds: seconds,
);
void main() {
  test('manual arrival updates offline after date and duration edits', () {
    final draft = plan('2026-12-10', seconds: 90000);
    final first = TripArrivalCalculator.calculate(draft)!;
    expect(first.basis, TripArrivalBasis.manual);
    expect(first.destinationDates!.start.iso, '2026-12-11');
    final edited = TripArrivalCalculator.calculate(
      draft.copyWith(
        departureDate: TripLocalDate(2026, 12, 12),
        plannedTravelSeconds: 0,
      ),
    )!;
    expect(edited.destinationDates!.start.iso, '2026-12-12');
    expect(edited.earliestAt, DateTime.utc(2026, 12, 11, 23));
  });
  test(
    'departure spans a 23 or 25 hour DST day and converts destination zone',
    () {
      final spring = TripArrivalCalculator.calculate(plan('2026-03-29'))!;
      final autumn = TripArrivalCalculator.calculate(plan('2026-10-25'))!;
      expect(
        spring.latestExclusiveAt!.difference(spring.earliestAt!).inHours,
        23,
      );
      expect(
        autumn.latestExclusiveAt!.difference(autumn.earliestAt!).inHours,
        25,
      );
      expect(spring.destinationDates!.start.iso, '2026-03-29');
      expect(spring.destinationDates!.lastDate.iso, '2026-03-30');
    },
  );
  test('unknown zones and missing durations never use phone time', () {
    expect(
      TripArrivalCalculator.calculate(plan('2026-12-10', origin: null)),
      isNull,
    );
    expect(
      TripArrivalCalculator.calculate(
        plan('2026-12-10', destination: 'Unknown/Zone'),
      ),
      isNull,
    );
    expect(
      TripArrivalCalculator.calculate(plan('2026-12-10', seconds: null)),
      isNull,
    );
  });
  test('road-only fallback retains a distinct basis and manual plan wins', () {
    final road = TripRoadEstimate(
      status: TripRoadStatus.available,
      durationSeconds: 7200,
      distanceM: 1000,
    );
    final fallback = TripArrivalCalculator.calculate(
      plan('2026-12-10', seconds: null),
      road: road,
    )!;
    final manual = TripArrivalCalculator.calculate(
      plan('2026-12-10', seconds: 0),
      road: road,
    )!;
    expect(fallback.basis, TripArrivalBasis.roadOnly);
    expect(manual.basis, TripArrivalBasis.manual);
    expect(fallback.earliestAt!.difference(manual.earliestAt!).inHours, 2);
  });
}
