import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';

const tripEntity = 'trip_draft';

Map<String, Object?> tripWireDraft(TripDraft draft) {
  Map<String, Object?>? place(TripPlace? value) => value == null
      ? null
      : {
          'latitude': value.point.latitude,
          'longitude': value.point.longitude,
          'timezone': value.timezoneId,
          'label': value.label,
          'label_kind': value.labelKind,
          'source_id': value.sourceId,
          'source_record_id': value.sourceRecordId,
          'attribution': value.attribution,
          'selection': value.selection.name,
        };
  return {
    'origin': place(draft.origin),
    'destination': place(draft.destination),
    'departure_date': draft.departureDate?.iso,
    'planned_travel_seconds': draft.plannedTravelSeconds,
    'stay': draft.stayPeriod?.toJson(),
  };
}

Map<String, Object?> tripWireRecord(TripDraft draft) => {
  'draft': tripWireDraft(draft),
  'created_at': draft.createdAt.toIso8601String(),
  'updated_at': draft.updatedAt.toIso8601String(),
};

TripDraft tripFromWire(String id, String ownerId, Map<String, Object?> record) {
  final input = record['draft']! as Map<String, Object?>;
  TripPlace? place(String field) {
    final json = input[field] as Map<String, Object?>?;
    return json == null
        ? null
        : TripPlace.fromJson({
            'point': {
              'latitude': json['latitude'],
              'longitude': json['longitude'],
            },
            'timezone_id': json['timezone'],
            'label': json['label'],
            'label_kind': json['label_kind'],
            'source_id': json['source_id'],
            'source_record_id': json['source_record_id'],
            'attribution': json['attribution'],
            'selection': json['selection'] ?? 'map',
          });
  }

  return TripDraft(
    id: id,
    ownerId: ownerId,
    createdAt: tripInstant(record['created_at']),
    updatedAt: tripInstant(record['updated_at']),
    origin: place('origin'),
    destination: place('destination'),
    departureDate: input['departure_date'] == null
        ? null
        : TripLocalDate.parse(input['departure_date']! as String),
    plannedTravelSeconds: input['planned_travel_seconds'] as int?,
    stayPeriod: input['stay'] == null
        ? null
        : TripLocalDateRange.fromJson(input['stay']! as Map<String, Object?>),
  );
}
