import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:flutter/foundation.dart' show immutable;

enum TripRoadStatus { available, unavailable, noRoute }

const tripMapRoutingProvider = 'geoapify-routing-v1';

enum TripGeometryStatus { available, unavailable }

@immutable
class TripRouteUsage {
  const new _(this.credits, this.budgetPolicy, this.chargeStatus);
  factory fromJson(Map<String, Object?> json) {
    final credits = json['credits'];
    final policy = json['budget_policy'];
    final status = json['charge_status'];
    if ((credits != null &&
            (credits is! num || !credits.isFinite || credits < 0)) ||
        !const ['soft_actual_cost', 'proxy'].contains(policy) ||
        !const ['settled', 'conservative', 'unknown'].contains(status)) {
      throw const FormatException('Invalid trip route usage.');
    }
    return TripRouteUsage._(
      (credits as num?)?.toDouble(),
      policy! as String,
      status! as String,
    );
  }
  final double? credits;
  final String budgetPolicy;
  final String chargeStatus;
  Map<String, Object?> toJson() => {
    'credits': credits,
    'budget_policy': budgetPolicy,
    'charge_status': chargeStatus,
  };
}

/// Provider segments are retained separately; no gap or last-mile connector.
@immutable
class TripRouteGeometry {
  const new _(this.lines);
  factory fromJson(Map<String, Object?> json) {
    try {
      if (json['type'] != 'MultiLineString') throw const FormatException();
      final lines = <List<TripGeoPoint>>[];
      for (final raw in json['coordinates']! as List<Object?>) {
        final line = <TripGeoPoint>[];
        for (final item in raw! as List<Object?>) {
          final pair = item! as List<Object?>;
          if (pair.length != 2 || pair[0] is! num || pair[1] is! num) {
            throw const FormatException();
          }
          line.add(
            TripGeoPoint(
              (pair[1]! as num).toDouble(),
              (pair[0]! as num).toDouble(),
            ),
          );
        }
        if (line.length < 2) throw const FormatException();
        lines.add(List.unmodifiable(line));
      }
      if (lines.isEmpty) throw const FormatException();
      return TripRouteGeometry._(List.unmodifiable(lines));
    } on Object {
      throw const FormatException('Invalid trip route geometry.');
    }
  }
  final List<List<TripGeoPoint>> lines;
  Map<String, Object?> toJson() => {
    'type': 'MultiLineString',
    'coordinates': [
      for (final line in lines)
        [
          for (final point in line) [point.longitude, point.latitude],
        ],
    ],
  };
}

@immutable
class TripRoadEstimate {
  new({
    required this.status,
    this.durationSeconds,
    this.distanceM,
    this.provider,
    this.attribution,
    this.fetchedAt,
    this.geometry,
    this.geometryStatus = TripGeometryStatus.unavailable,
    this.geometryReason,
    this.usage,
  }) {
    if ((geometryStatus == TripGeometryStatus.available) !=
            (geometry != null) ||
        (geometry != null && status != TripRoadStatus.available)) {
      throw ArgumentError('Invalid trip road geometry status.');
    }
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
      final geometryJson = json['geometry'];
      final geometryStatus = switch (json['geometry_status']) {
        'available' => TripGeometryStatus.available,
        'unavailable' || null => TripGeometryStatus.unavailable,
        _ => throw const FormatException(),
      };
      return TripRoadEstimate(
        status: status,
        geometry: geometryJson == null
            ? null
            : TripRouteGeometry.fromJson(geometryJson as Map<String, Object?>),
        geometryStatus: geometryStatus,
        geometryReason: json['geometry_reason'] as String?,
        usage: json['usage'] == null
            ? null
            : TripRouteUsage.fromJson(json['usage']! as Map<String, Object?>),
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
  final TripRouteGeometry? geometry;
  final TripGeometryStatus geometryStatus;
  final String? geometryReason;
  final TripRouteUsage? usage;
  bool get supportsPlanningMap => provider == tripMapRoutingProvider;
  final double? durationSeconds;
  final double? distanceM;
  final String? provider;
  final String? attribution;
  final DateTime? fetchedAt;
  Map<String, Object?> toJson() => {
    'status': status == TripRoadStatus.noRoute ? 'no_route' : status.name,
    'geometry': geometry?.toJson(),
    'geometry_status': geometryStatus.name,
    'geometry_reason': geometryReason,
    'usage': usage?.toJson(),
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
