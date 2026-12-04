import 'dart:convert';

import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_auto_completion.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';

const fishingSessionEntity = 'fishing_session';
const fishingEventEntity = 'fishing_event';
const fishingPlacePhotoEntity = 'fishing_place_photo';
const Set<String> fishingSyncEntities = {
  fishingSessionEntity,
  fishingEventEntity,
  fishingPlacePhotoEntity,
};

Map<String, Object?> fishingObject(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const FormatException('Invalid private fishing record.');
  }
  return value;
}

/// Validates client-reported facts, not the accuracy of a sensor or AI model.
Map<String, Object?> validateFishingWire(
  String owner,
  String entity,
  String id,
  Map<String, Object?> data,
) {
  switch (entity) {
    case fishingSessionEntity:
      if (data.containsKey('deleted') && data['deleted'] is! bool) {
        throw const FormatException('Invalid session deletion flag.');
      }
      final session = FishingSession.fromJson(fishingObject(data['session']));
      if (session.ownerId != owner || session.id != id) {
        throw const FormatException('Fishing session scope mismatch.');
      }
      final raw = data['completion_evidence'];
      if (raw != null) {
        final receipt = FishingAutoCompletionEvidence(fishingObject(raw));
        if (receipt.ownerId != owner ||
            receipt.sessionId != id ||
            receipt.detectedAt != session.endedAt) {
          throw const FormatException('Fishing completion scope mismatch.');
        }
      }
    case fishingEventEntity:
      final event = FishingSessionEvent.fromJson(fishingObject(data['event']));
      if (event.ownerId != owner || event.id != id) {
        throw const FormatException('Fishing event scope mismatch.');
      }
      final raw = data['catch_details'];
      if (raw != null) {
        final detail = FishingCatchDetails.fromJson(fishingObject(raw));
        if (detail.ownerId != owner ||
            detail.eventId != id ||
            detail.sessionId != event.sessionId ||
            event.type != FishingEventType.catchMark ||
            detail.deleted != event.deleted) {
          throw const FormatException('Fishing catch scope mismatch.');
        }
      }
      final time = data['mutation_recorded_at'];
      if (time is! String || DateTime.tryParse(time)?.isUtc != true) {
        throw const FormatException('Invalid fishing mutation time.');
      }
      final ids = data['photo_ids'];
      if (ids is! List<Object?> || ids.any((id) => id is! String)) {
        throw const FormatException('Invalid fishing photo references.');
      }
    case fishingPlacePhotoEntity:
      final photo = FishingPlacePhoto.fromJson(fishingObject(data['photo']));
      if (photo.ownerId != owner ||
          photo.id != id ||
          data['media_id'] != null && data['media_id'] != photo.mediaId) {
        throw const FormatException('Fishing place photo scope mismatch.');
      }
    default:
      throw const FormatException('Unknown fishing entity.');
  }
  // Deep copy: callers cannot mutate stored variants.
  final keys = switch (entity) {
    fishingSessionEntity => {
      'session',
      'completion_evidence',
      if (data['deleted'] == true) 'deleted',
    },
    fishingEventEntity => {
      'event',
      'catch_details',
      'photo_ids',
      'mutation_recorded_at',
      'origin_device_id',
    },
    fishingPlacePhotoEntity => {'photo', 'media_id'},
    _ => <String>{},
  };
  return fishingObject(
    jsonDecode(
      jsonEncode({
        for (final entry in data.entries)
          if (keys.contains(entry.key)) entry.key: entry.value,
      }),
    ),
  );
}

bool fishingJsonEqual(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every(
          (key) => b.containsKey(key) && fishingJsonEqual(a[key], b[key]),
        );
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        List.generate(
          a.length,
          (index) => index,
        ).every((index) => fishingJsonEqual(a[index], b[index]));
  }
  return a == b;
}

/// Objects merge by field; lists and provenance receipts are atomic values.
({Map<String, Object?>? value, Set<String> conflicts}) mergeFishingCatch(
  Map<String, Object?> baseline,
  Map<String, Object?> local,
  Map<String, Object?> remote, {
  Map<String, bool> choices = const {},
}) {
  final conflicts = <String>{};
  Object? merge(Object? base, Object? ours, Object? theirs, String path) {
    if (fishingJsonEqual(ours, theirs) || fishingJsonEqual(theirs, base)) {
      return ours;
    }
    if (fishingJsonEqual(ours, base)) return theirs;
    if (base is Map<String, Object?> &&
        ours is Map<String, Object?> &&
        theirs is Map<String, Object?> &&
        !const [
          'ai_snapshot',
          'tackle_snapshots',
          'photo_bindings',
        ].contains(path.split('.').last)) {
      return {
        for (final key in {...base.keys, ...ours.keys, ...theirs.keys})
          key: merge(base[key], ours[key], theirs[key], '$path.$key'),
      };
    }
    final choice = choices[path];
    if (choice != null) return choice ? ours : theirs;
    conflicts.add(path);
    return ours;
  }

  final deleted = fishingObject(local['event'])['deleted'];
  final remoteDeleted = fishingObject(remote['event'])['deleted'];
  if (deleted != remoteDeleted) return (value: null, conflicts: {'deleted'});
  final originalBase = baseline['catch_details'];
  // A known absent card has the same unknown fields as the empty form.
  final baseCatch =
      originalBase ??
      {
        'input': CatchDetailsInput().toJson(),
        'ai_snapshot': null,
        'tackle_snapshots': <Object?>[],
        'photo_bindings': <Object?>[],
      };
  final ours = local['catch_details'];
  final theirs = remote['catch_details'];
  if (baseCatch is! Map<String, Object?> ||
      ours is! Map<String, Object?> ||
      theirs is! Map<String, Object?>) {
    return (value: null, conflicts: {'catch_details'});
  }
  final mergedInput = merge(
    baseCatch['input'],
    ours['input'],
    theirs['input'],
    'input',
  );
  final result = {
    ...remote,
    'event': local['event'],
    'photo_ids': [
      ...{
        ...(local['photo_ids']! as List).cast<String>(),
        ...(remote['photo_ids']! as List).cast<String>(),
      },
    ],
    'mutation_recorded_at': local['mutation_recorded_at'],
    'catch_details': {
      ...theirs,
      'input': mergedInput,
      'ai_snapshot': merge(
        baseCatch['ai_snapshot'],
        ours['ai_snapshot'],
        theirs['ai_snapshot'],
        'ai_snapshot',
      ),
      'tackle_snapshots': merge(
        baseCatch['tackle_snapshots'],
        ours['tackle_snapshots'],
        theirs['tackle_snapshots'],
        'tackle_snapshots',
      ),
      'photo_bindings': merge(
        baseCatch['photo_bindings'],
        ours['photo_bindings'],
        theirs['photo_bindings'],
        'photo_bindings',
      ),
      'version':
          ((ours['version']! as int) > (theirs['version']! as int)
              ? ours['version']! as int
              : theirs['version']! as int) +
          1,
      'updated_at': local['mutation_recorded_at'],
    },
  };
  if (conflicts.isNotEmpty) return (value: null, conflicts: conflicts);
  try {
    final event = FishingSessionEvent.fromJson(fishingObject(result['event']));
    validateFishingWire(event.ownerId, fishingEventEntity, event.id, result);
    // Constructor also checks group outcomes against the explicit total.
    CatchDetailsInput.fromJson(
      fishingObject(fishingObject(result['catch_details'])['input']),
    );
    return (value: result, conflicts: <String>{});
  } on Object {
    return (value: null, conflicts: {'incompatible_fields'});
  }
}
