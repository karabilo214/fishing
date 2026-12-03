import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';

enum FishingEventType {
  bite('bite'),
  baitChange('bait_change'),
  catchMark('catch'),
  pointChange('point_change');

  new(this.wire);
  final String wire;
}

final _eventUuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
DateTime _eventTime(Object? value) {
  if (value is! String) throw const FormatException('Invalid event time.');
  final time = DateTime.tryParse(value);
  if (time == null || !time.isUtc) {
    throw const FormatException('Invalid event time.');
  }
  return time;
}

Map<String, Object?> _eventObject(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const FormatException('Invalid fishing event.');
  }
  return value;
}

GridPoint? _eventPoint(GridPoint? point) {
  if (point == null) return null;
  if (!point.latitude.isFinite ||
      !point.longitude.isFinite ||
      point.latitude.abs() > 90 ||
      point.longitude.abs() > 180) {
    throw const FormatException('Invalid event point.');
  }
  final value = GridPoint.rounded(point.latitude, point.longitude);
  return GridPoint(
    value.latitude == 0 ? 0 : value.latitude,
    value.longitude == 0 ? 0 : value.longitude,
  );
}

class FishingEventPlace {
  new({required this.source, GridPoint? point}) : point = _eventPoint(point) {
    if (!const [
          'initial_context',
          'device_grid',
          'reported_unknown',
        ].contains(source) ||
        source == 'device_grid' && point == null ||
        source == 'reported_unknown' && point != null ||
        point != null &&
            (!point.latitude.isFinite ||
                !point.longitude.isFinite ||
                point.latitude.abs() > 90 ||
                point.longitude.abs() > 180)) {
      throw const FormatException('Invalid event place.');
    }
  }
  factory fromJson(Map<String, Object?> json) {
    final raw = json['point'];
    final data = raw == null ? null : _eventObject(raw);
    return FishingEventPlace(
      source: json['source']! as String,
      point: data == null
          ? null
          : GridPoint(
              (data['latitude']! as num).toDouble(),
              (data['longitude']! as num).toDouble(),
            ),
    );
  }
  final GridPoint? point;
  final String source;
  Map<String, Object?> toJson() => {
    'source': source,
    'point': point == null
        ? null
        : {
            'latitude': point!.latitude,
            'longitude': point!.longitude,
            'precision': 'grid_0.01_degree',
          },
  };
}

class FishingSessionEvent {
  new({
    required this.id,
    required this.ownerId,
    required this.sessionId,
    required this.version,
    required this.type,
    required this.occurredAt,
    required this.recordedAt,
    required this.localOrdinal,
    required this.place,
    required this.requestFingerprint,
    this.locationEventId,
    this.pointSnapshot,
    this.pointReceivedAt,
    this.deleted = false,
    this.origin = 'quick_mark',
    this.lateEntry = false,
  }) {
    if (!const ['quick_mark', 'catch_details'].contains(origin) ||
        origin == 'catch_details' && type != FishingEventType.catchMark ||
        lateEntry && origin != 'catch_details') {
      throw const FormatException('Invalid event origin.');
    }
    if (!_eventUuid.hasMatch(id) ||
        !_eventUuid.hasMatch(sessionId) ||
        ownerId != 'guest' && !_eventUuid.hasMatch(ownerId) ||
        version < 1 ||
        localOrdinal < 1 ||
        !occurredAt.isUtc ||
        !recordedAt.isUtc ||
        recordedAt.isBefore(occurredAt) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(requestFingerprint) ||
        locationEventId != null && !_eventUuid.hasMatch(locationEventId!)) {
      throw const FormatException('Invalid fishing event identity.');
    }
    if (type == FishingEventType.pointChange
        ? (locationEventId != id || pointSnapshot == null)
        : (pointSnapshot != null || pointReceivedAt != null)) {
      throw const FormatException('Invalid event context.');
    }
    if (pointReceivedAt != null &&
            (!pointReceivedAt!.isUtc ||
                pointReceivedAt!.isBefore(occurredAt) ||
                place.point == null) ||
        pointSnapshot != null &&
            pointSnapshot!.capturedAt != (pointReceivedAt ?? occurredAt)) {
      throw const FormatException('Invalid point receipt.');
    }
  }
  factory fromJson(Map<String, Object?> data) {
    if (data['schema_version'] != 'fishing-session-event/v1' ||
        data['time_source'] != 'device_clock') {
      throw const FormatException('Unknown fishing event.');
    }
    return FishingSessionEvent(
      id: data['id']! as String,
      ownerId: data['owner_id']! as String,
      sessionId: data['session_id']! as String,
      version: data['version']! as int,
      type: FishingEventType.values.firstWhere(
        (type) => type.wire == data['type'],
      ),
      occurredAt: _eventTime(data['occurred_at']),
      recordedAt: _eventTime(data['recorded_at']),
      localOrdinal: data['local_ordinal']! as int,
      place: FishingEventPlace.fromJson(_eventObject(data['place'])),
      requestFingerprint: data['request_fingerprint']! as String,
      locationEventId: data['location_event_id'] as String?,
      pointSnapshot: data['point_snapshot'] == null
          ? null
          : FishingInitialSnapshot.fromJson(
              _eventObject(data['point_snapshot']),
            ),
      pointReceivedAt: data['point_received_at'] == null
          ? null
          : _eventTime(data['point_received_at']),
      deleted: data['deleted']! as bool,
      origin: data['origin'] as String? ?? 'quick_mark',
      lateEntry: data['late_entry'] as bool? ?? false,
    );
  }
  final String origin;
  final bool lateEntry;
  final String id;
  final String ownerId;
  final String sessionId;
  final String requestFingerprint;
  final int version;
  final int localOrdinal;
  final FishingEventType type;
  final DateTime occurredAt;
  final DateTime recordedAt;
  final bool deleted;
  final FishingEventPlace place;
  final String? locationEventId;
  final FishingInitialSnapshot? pointSnapshot;
  final DateTime? pointReceivedAt;
  int get biteContribution =>
      !deleted &&
          (type == FishingEventType.bite || type == FishingEventType.catchMark)
      ? 1
      : 0;
  int get catchContribution =>
      !deleted && type == FishingEventType.catchMark ? 1 : 0;
  FishingSessionEvent revise({
    String? ownerId,
    bool? deleted,
    FishingEventPlace? place,
    FishingInitialSnapshot? pointSnapshot,
    DateTime? pointReceivedAt,
  }) => FishingSessionEvent(
    id: id,
    ownerId: ownerId ?? this.ownerId,
    sessionId: sessionId,
    version: version + 1,
    type: type,
    occurredAt: occurredAt,
    recordedAt: recordedAt,
    localOrdinal: localOrdinal,
    place: place ?? this.place,
    requestFingerprint: requestFingerprint,
    locationEventId: locationEventId,
    pointSnapshot: pointSnapshot ?? this.pointSnapshot,
    pointReceivedAt: pointReceivedAt ?? this.pointReceivedAt,
    deleted: deleted ?? this.deleted,
    origin: origin,
    lateEntry: lateEntry,
  );
  Map<String, Object?> toJson() => {
    'schema_version': 'fishing-session-event/v1',
    'id': id,
    'owner_id': ownerId,
    'session_id': sessionId,
    'version': version,
    'type': type.wire,
    'occurred_at': occurredAt.toIso8601String(),
    'recorded_at': recordedAt.toIso8601String(),
    'time_source': 'device_clock',
    'local_ordinal': localOrdinal,
    'place': place.toJson(),
    'location_event_id': locationEventId,
    'point_snapshot': pointSnapshot?.toJson(),
    'point_received_at': pointReceivedAt?.toIso8601String(),
    'request_fingerprint': requestFingerprint,
    'deleted': deleted,
    'origin': origin,
    'late_entry': lateEntry,
  };
}

class FishingSessionActivity {
  new({required List<FishingSessionEvent> events, required this.currentPlace})
    : events = List.unmodifiable(events);
  final List<FishingSessionEvent> events;
  final FishingEventPlace currentPlace;
  int get biteMarks =>
      events.fold(0, (sum, event) => sum + event.biteContribution);
  int get catchMarks =>
      events.fold(0, (sum, event) => sum + event.catchContribution);
}
