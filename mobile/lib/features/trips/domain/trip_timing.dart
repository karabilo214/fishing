import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:flutter/foundation.dart' show immutable;

enum TripRoadStatus { available, unavailable, noRoute }

@immutable
class TripRoadEstimate {
  new({
    required this.status,
    this.durationSeconds,
    this.distanceM,
    this.provider,
    this.attribution,
    this.fetchedAt,
  }) {
    if ((durationSeconds != null &&
            (!durationSeconds!.isFinite || durationSeconds! < 0)) ||
        (distanceM != null && (!distanceM!.isFinite || distanceM! < 0)) ||
        (status == TripRoadStatus.available &&
            (durationSeconds == null || distanceM == null)) ||
        (status != TripRoadStatus.available &&
            (durationSeconds != null || distanceM != null))) {
      throw ArgumentError('Invalid trip road estimate.');
    }
  }
  factory fromJson(Map<String, Object?> json) {
    try {
      final status = switch (json['status']) {
        'available' => TripRoadStatus.available,
        'unavailable' => TripRoadStatus.unavailable,
        'no_route' => TripRoadStatus.noRoute,
        _ => throw const FormatException(),
      };
      return TripRoadEstimate(
        status: status,
        durationSeconds: (json['duration_seconds'] as num?)?.toDouble(),
        distanceM: (json['distance_m'] as num?)?.toDouble(),
        provider: json['provider'] as String?,
        attribution: json['attribution'] as String?,
        fetchedAt: json['fetched_at'] == null
            ? null
            : tripInstant(json['fetched_at']),
      );
    } on Object {
      throw const FormatException('Invalid trip road estimate.');
    }
  }
  final TripRoadStatus status;
  final double? durationSeconds;
  final double? distanceM;
  final String? provider;
  final String? attribution;
  final DateTime? fetchedAt;
  Map<String, Object?> toJson() => {
    'status': status == TripRoadStatus.noRoute ? 'no_route' : status.name,
    'duration_seconds': durationSeconds,
    'distance_m': distanceM,
    'provider': provider,
    'attribution': attribution,
    'fetched_at': fetchedAt?.toUtc().toIso8601String(),
  };
}

enum TripArrivalBasis { manual, roadOnly }

enum TripArrivalStatus { available, unavailable }

/// Resolver-provided dates in the destination zone. No phone-zone conversion.
@immutable
class TripArrivalDates {
  new({
    required this.status,
    this.basis,
    this.earliestAt,
    this.latestExclusiveAt,
    this.destinationDates,
    this.reason,
  }) {
    if (status == TripArrivalStatus.available &&
        (basis == null ||
            earliestAt == null ||
            latestExclusiveAt == null ||
            destinationDates == null ||
            !earliestAt!.isBefore(latestExclusiveAt!))) {
      throw ArgumentError('Invalid trip arrival dates.');
    }
    if (status == TripArrivalStatus.unavailable &&
        (basis != null ||
            earliestAt != null ||
            latestExclusiveAt != null ||
            destinationDates != null)) {
      throw ArgumentError('Invalid trip arrival dates.');
    }
  }
  factory fromJson(Map<String, Object?> json) {
    try {
      final status = switch (json['status']) {
        'available' => TripArrivalStatus.available,
        'unavailable' => TripArrivalStatus.unavailable,
        _ => throw const FormatException(),
      };
      final basis = switch (json['basis']) {
        'manual' => TripArrivalBasis.manual,
        'road_only' => TripArrivalBasis.roadOnly,
        null => null,
        _ => throw const FormatException(),
      };
      final start = json['destination_local_start_date'];
      final end = json['destination_local_end_exclusive_date'];
      return TripArrivalDates(
        status: status,
        basis: basis,
        earliestAt: json['earliest_at'] == null
            ? null
            : tripInstant(json['earliest_at']),
        latestExclusiveAt: json['latest_exclusive_at'] == null
            ? null
            : tripInstant(json['latest_exclusive_at']),
        destinationDates: start == null && end == null
            ? null
            : TripLocalDateRange(
                start: TripLocalDate.parse(start! as String),
                endExclusive: TripLocalDate.parse(end! as String),
              ),
        reason: json['reason'] as String?,
      );
    } on Object {
      throw const FormatException('Invalid trip arrival dates.');
    }
  }
  final TripArrivalStatus status;
  final TripArrivalBasis? basis;
  final DateTime? earliestAt;
  final DateTime? latestExclusiveAt;
  final TripLocalDateRange? destinationDates;
  final String? reason;
  Map<String, Object?> toJson() => {
    'status': status.name,
    'basis': basis == null
        ? null
        : basis == TripArrivalBasis.manual
        ? 'manual'
        : 'road_only',
    'earliest_at': earliestAt?.toUtc().toIso8601String(),
    'latest_exclusive_at': latestExclusiveAt?.toUtc().toIso8601String(),
    'destination_local_start_date': destinationDates?.start.iso,
    'destination_local_end_exclusive_date': destinationDates?.endExclusive.iso,
    'reason': reason,
  };
}
