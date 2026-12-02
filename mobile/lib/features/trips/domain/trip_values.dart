import 'package:flutter/foundation.dart' show immutable;

/// A Gregorian calendar date, never a departure instant at an assumed hour.
@immutable
class TripLocalDate implements Comparable<TripLocalDate> {
  new(this.year, this.month, this.day) {
    final value = DateTime.utc(year, month, day);
    if (year < 1 ||
        year > 9999 ||
        value.year != year ||
        value.month != month ||
        value.day != day) {
      throw ArgumentError('Invalid trip calendar date.');
    }
  }
  factory parse(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      throw const FormatException('Invalid trip calendar date.');
    }
    try {
      return TripLocalDate(
        int.parse(value.substring(0, 4)),
        int.parse(value.substring(5, 7)),
        int.parse(value.substring(8, 10)),
      );
    } on Object {
      throw const FormatException('Invalid trip calendar date.');
    }
  }
  final int year;
  final int month;
  final int day;
  String get iso =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  //  Only for calendar formatting/arithme
  // tic. This does not resolve a time zone.
  DateTime get calendarValue => DateTime.utc(year, month, day);
  TripLocalDate addDays(int days) {
    final next = DateTime.utc(year, month, day + days);
    return TripLocalDate(next.year, next.month, next.day);
  }

  @override
  int compareTo(TripLocalDate other) => iso.compareTo(other.iso);
  @override
  bool operator ==(Object other) => other is TripLocalDate && iso == other.iso;
  @override
  int get hashCode => Object.hash(year, month, day);
}

@immutable
class TripGeoPoint {
  new(double latitude, double longitude)
    : latitude = latitude == 0 ? 0 : latitude,
      longitude = longitude == 0 ? 0 : longitude {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError('Invalid trip point.');
    }
  }
  factory fromJson(Map<String, Object?> json) {
    final lat = json['latitude'];
    final lon = json['longitude'];
    if (lat is! num || lon is! num) {
      throw const FormatException('Invalid trip point.');
    }
    try {
      return TripGeoPoint(lat.toDouble(), lon.toDouble());
    } on Object {
      throw const FormatException('Invalid trip point.');
    }
  }
  final double latitude;
  final double longitude;
  Map<String, Object?> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
  };
  @override
  bool operator ==(Object other) =>
      other is TripGeoPoint &&
      latitude == other.latitude &&
      longitude == other.longitude;
  @override
  int get hashCode => Object.hash(latitude, longitude);
}

enum TripPlaceSelection { map, search }

/// Coordinates and optional metadata from the chosen map/search provider.
/// An absent zone remains unknown; a country is not treated as a time zone.
@immutable
class TripPlace {
  new({
    required this.point,
    this.label,
    this.labelKind,
    this.timezoneId,
    this.sourceId,
    this.sourceRecordId,
    this.attribution,
    this.selection = TripPlaceSelection.map,
  }) {
    if (labelKind != null &&
        !const ['place_name', 'nearby_address'].contains(labelKind)) {
      throw ArgumentError('Invalid trip place label kind.');
    }
    if (timezoneId != null && !tripNamedTimezone(timezoneId!)) {
      throw ArgumentError('A named trip time zone is required.');
    }
  }
  factory fromJson(Map<String, Object?> json) {
    try {
      final point = json['point'];
      final selection = json['selection'];
      if (point is! Map<String, Object?> ||
          !const ['map', 'search'].contains(selection)) {
        throw const FormatException('Invalid trip place.');
      }
      return TripPlace(
        point: TripGeoPoint.fromJson(point),
        label: json['label'] as String?,
        labelKind: json['label_kind'] as String?,
        timezoneId: json['timezone_id'] as String?,
        sourceId: json['source_id'] as String?,
        sourceRecordId: json['source_record_id'] as String?,
        attribution: json['attribution'] as String?,
        selection: selection == 'search'
            ? TripPlaceSelection.search
            : TripPlaceSelection.map,
      );
    } on Object {
      throw const FormatException('Invalid trip place.');
    }
  }
  final TripGeoPoint point;
  final String? label;
  final String? labelKind;
  final String? timezoneId;
  final String? sourceId;
  final String? sourceRecordId;
  final String? attribution;
  final TripPlaceSelection selection;
  Map<String, Object?> toJson() => {
    'point': point.toJson(),
    'label': label,
    'label_kind': labelKind,
    'timezone_id': timezoneId,
    'source_id': sourceId,
    'source_record_id': sourceRecordId,
    'attribution': attribution,
    'selection': selection.name,
  };
}

/// Explicit destination calendar dates [start, endExclusive).
/// These are calendar dates, not elapsed hours.
@immutable
class TripLocalDateRange {
  new({required this.start, required this.endExclusive}) {
    if (start.compareTo(endExclusive) >= 0) {
      throw ArgumentError('Invalid trip date period.');
    }
  }
  factory fromJson(Map<String, Object?> json) {
    try {
      return TripLocalDateRange(
        start: TripLocalDate.parse(json['start_date']! as String),
        endExclusive: TripLocalDate.parse(
          json['end_exclusive_date']! as String,
        ),
      );
    } on Object {
      throw const FormatException('Invalid trip date period.');
    }
  }
  final TripLocalDate start;
  final TripLocalDate endExclusive;
  TripLocalDate get lastDate => endExclusive.addDays(-1);
  Map<String, Object?> toJson() => {
    'start_date': start.iso,
    'end_exclusive_date': endExclusive.iso,
  };
}

/// A resolved half-open UTC window with an explicit calendar/bucketing zone.
/// Resolving a departure date into this window belongs to a trusted resolver;
/// the mobile model never assumes that a local day lasts exactly 24 hours.
@immutable
class TripUtcWindow {
  new({
    required DateTime startAt,
    required DateTime endAt,
    required this.timezoneId,
  }) : startAt = startAt.toUtc(),
       endAt = endAt.toUtc() {
    if (!this.startAt.isBefore(this.endAt) || !tripNamedTimezone(timezoneId)) {
      throw ArgumentError('Invalid trip UTC window.');
    }
  }
  factory fromJson(Map<String, Object?> json) {
    try {
      return TripUtcWindow(
        startAt: tripInstant(json['start_at']),
        endAt: tripInstant(json['end_at']),
        timezoneId: json['timezone']! as String,
      );
    } on Object {
      throw const FormatException('Invalid trip UTC window.');
    }
  }
  final DateTime startAt;
  final DateTime endAt;
  final String timezoneId;
  TripUtcWindow shifted(
    Duration elapsed, {
    required String destinationTimezoneId,
  }) => TripUtcWindow(
    startAt: startAt.add(elapsed),
    endAt: endAt.add(elapsed),
    timezoneId: destinationTimezoneId,
  );
  Map<String, Object?> toJson() => {
    'start_at': startAt.toIso8601String(),
    'end_at': endAt.toIso8601String(),
    'timezone': timezoneId,
  };
}

/// Syntax only. The resolver checks IANA existence and day boundaries.
bool tripNamedTimezone(String value) =>
    value == 'UTC' ||
    RegExp(r'^[A-Za-z_+-]+(?:/[A-Za-z0-9_+-]+)+$').hasMatch(value);

DateTime tripInstant(Object? value) {
  if (value is! String || !RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value)) {
    throw const FormatException('Explicit trip instant required.');
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null) throw const FormatException('Invalid trip instant.');
  return parsed.toUtc();
}
