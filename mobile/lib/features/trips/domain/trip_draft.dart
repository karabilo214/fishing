import 'dart:convert';

import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:flutter/foundation.dart' show immutable;

/// A private, potentially incomplete local plan. Saving it does not require AI.
@immutable
class TripDraft {
  new({
    required this.id,
    required this.ownerId,
    required DateTime createdAt,
    required DateTime updatedAt,
    this.origin,
    this.destination,
    this.departureDate,
    this.plannedTravelSeconds,
    this.stayPeriod,
  }) : createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
    if (!_uuid.hasMatch(id) ||
        (ownerId != 'guest' && !_uuid.hasMatch(ownerId)) ||
        this.updatedAt.isBefore(this.createdAt) ||
        (plannedTravelSeconds != null && plannedTravelSeconds! < 0)) {
      throw ArgumentError('Invalid trip draft.');
    }
  }
  factory fromJson(Map<String, Object?> json) {
    try {
      if (json['schema_version'] != 'trip-draft/v1') {
        throw const FormatException('Unsupported trip draft.');
      }
      TripPlace? place(String field) => json[field] == null
          ? null
          : TripPlace.fromJson(json[field]! as Map<String, Object?>);
      return TripDraft(
        id: json['id']! as String,
        ownerId: json['owner_id']! as String,
        createdAt: tripInstant(json['created_at']),
        updatedAt: tripInstant(json['updated_at']),
        origin: place('origin'),
        destination: place('destination'),
        departureDate: json['departure_date'] == null
            ? null
            : TripLocalDate.parse(json['departure_date']! as String),
        plannedTravelSeconds: json['planned_travel_seconds'] as int?,
        stayPeriod: json['stay_period'] == null
            ? null
            : TripLocalDateRange.fromJson(
                json['stay_period']! as Map<String, Object?>,
              ),
      );
    } on Object {
      throw const FormatException('Invalid trip draft.');
    }
  }
  static final _uuid = RegExp(
    r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
  );
  final String id;
  final String ownerId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final TripPlace? origin;
  final TripPlace? destination;
  final TripLocalDate? departureDate;
  final int? plannedTravelSeconds;
  final TripLocalDateRange? stayPeriod;

  Map<String, Object?> toJson() => {
    'schema_version': 'trip-draft/v1',
    'id': id,
    'owner_id': ownerId,
    'origin': origin?.toJson(),
    'destination': destination?.toJson(),
    'departure_date': departureDate?.iso,
    'planned_travel_seconds': plannedTravelSeconds,
    'stay_period': stayPeriod?.toJson(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  /// Metadata edits do not invalidate facts; geometry, dates and zones do.
  String get factContextKey => jsonEncode({
    'origin': origin?.point.toJson(),
    'origin_timezone': origin?.timezoneId,
    'destination': destination?.point.toJson(),
    'destination_timezone': destination?.timezoneId,
    'departure_date': departureDate?.iso,
    'planned_travel_seconds': plannedTravelSeconds,
    'stay_period': stayPeriod?.toJson(),
  });

  TripDraft copyWith({
    TripPlace? origin,
    bool clearOrigin = false,
    TripPlace? destination,
    bool clearDestination = false,
    TripLocalDate? departureDate,
    bool clearDepartureDate = false,
    int? plannedTravelSeconds,
    bool clearPlannedTravel = false,
    TripLocalDateRange? stayPeriod,
    bool clearStayPeriod = false,
    DateTime? updatedAt,
  }) => TripDraft(
    id: id,
    ownerId: ownerId,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    origin: clearOrigin ? null : origin ?? this.origin,
    destination: clearDestination ? null : destination ?? this.destination,
    departureDate: clearDepartureDate
        ? null
        : departureDate ?? this.departureDate,
    plannedTravelSeconds: clearPlannedTravel
        ? null
        : plannedTravelSeconds ?? this.plannedTravelSeconds,
    stayPeriod: clearStayPeriod ? null : stayPeriod ?? this.stayPeriod,
  );

  TripDraft withOwner(String ownerId, {DateTime? updatedAt}) => TripDraft(
    id: id,
    ownerId: ownerId,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    origin: origin,
    destination: destination,
    departureDate: departureDate,
    plannedTravelSeconds: plannedTravelSeconds,
    stayPeriod: stayPeriod,
  );
}
