import 'package:fishtactix/features/trips/domain/trip_forecast.dart';
import 'package:fishtactix/features/trips/domain/trip_timing.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';

/// A validated objective observation. It contains no AI recommendation.
class TripPreview {
  const new({
    required this.road,
    required this.arrival,
    required this.stayForecast,
    required this.afterArrivalForecast,
    required this.uncertainUntilAt,
  });

  factory fromJson(Map<String, Object?> json) {
    try {
      if (json['schema_version'] != 'trip-preview/v1') {
        throw const FormatException();
      }
      TripForecastWindow? forecast(String field) {
        final value = json[field]! as Map<String, Object?>;
        if (value['status'] != 'available' &&
            value['status'] != 'unavailable') {
          throw const FormatException();
        }
        final window = value['window'];
        if (value['status'] == 'unavailable') {
          if (window != null) throw const FormatException();
          return null;
        }
        return TripForecastWindow.fromJson(window! as Map<String, Object?>);
      }

      final after = json['after_arrival_forecast']! as Map<String, Object?>;
      return TripPreview(
        road: TripRoadEstimate.fromJson(json['road']! as Map<String, Object?>),
        arrival: TripArrivalDates.fromJson(
          json['arrival']! as Map<String, Object?>,
        ),
        stayForecast: forecast('stay_forecast'),
        afterArrivalForecast: forecast('after_arrival_forecast'),
        uncertainUntilAt: after['uncertain_until_at'] == null
            ? null
            : tripInstant(after['uncertain_until_at']),
      );
    } on Object {
      throw const FormatException('Invalid trip preview.');
    }
  }
  final TripRoadEstimate road;
  final TripArrivalDates arrival;
  final TripForecastWindow? stayForecast;
  final TripForecastWindow? afterArrivalForecast;
  final DateTime? uncertainUntilAt;
}
