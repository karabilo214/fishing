import 'dart:convert';

import 'package:fishtactix/features/species/domain/species_catalog.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';

Map<String, Object?> _object(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const FormatException('Invalid fishing session.');
  }
  return value;
}

DateTime _instant(Object? value) {
  if (value is! String) throw const FormatException('Invalid fishing instant.');
  final time = DateTime.tryParse(value);
  if (time == null || !time.isUtc) {
    throw const FormatException('Invalid fishing instant.');
  }
  return time;
}

Object? _freezeValue(Object? value) {
  if (value is Map<String, Object?>) {
    return Map<String, Object?>.unmodifiable(
      value.map((key, item) => MapEntry(key, _freezeValue(item))),
    );
  }
  if (value is List<Object?>) {
    return List<Object?>.unmodifiable(value.map(_freezeValue));
  }
  return value;
}

Map<String, Object?> _freeze(Map<String, Object?> value) =>
    _freezeValue(jsonDecode(jsonEncode(value)))! as Map<String, Object?>;
final _uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
final _sha = RegExp(r'^[0-9a-f]{64}$');

String fishingRigKey(String owner, String sessionId) =>
    'fishing-forecast-rig/v1/$owner/$sessionId';

class FishingStartInput {
  new({
    this.placeName,
    GridPoint? point,
    this.waterbodyId,
    GridPoint? section,
    this.targetSpecies,
    this.method,
    this.timezone,
    this.language,
    String? placePhotoId,
    bool photoContext = false,
    this.placeContextProjected = false,
  }) : photoContext = photoContext || placePhotoId != null,
       point = _point(point),
       section = _point(section) {
    for (final text in [placeName, method, timezone, language]) {
      if (text != null && (text.trim().isEmpty || text.length > 500)) {
        throw const FormatException('Invalid fishing context.');
      }
    }
    if (placePhotoId != null && !_uuid.hasMatch(placePhotoId)) {
      throw const FormatException('Invalid place photo identity.');
    }
    if (placeName == null &&
        this.point == null &&
        waterbodyId == null &&
        !this.photoContext) {
      throw const FormatException('A fishing place is required.');
    }
    if (waterbodyId != null && !_uuid.hasMatch(waterbodyId!)) {
      throw const FormatException('Invalid waterbody identity.');
    }
    final target = targetSpecies;
    if (target != null &&
        (!_uuid.hasMatch(target.speciesId) ||
            !_sha.hasMatch(target.catalogVersion) ||
            target.scientificName.trim().isEmpty)) {
      throw const FormatException('Invalid species identity.');
    }
    if (section != null && waterbodyId == null) {
      throw const FormatException('Section requires a waterbody.');
    }
  }
  factory fromJson(Map<String, Object?> data) {
    GridPoint? point(String key) {
      final raw = data[key];
      if (raw == null) return null;
      final map = _object(raw);
      return GridPoint(
        (map['latitude']! as num).toDouble(),
        (map['longitude']! as num).toDouble(),
      );
    }

    final species = data['target_species'];
    final target = species == null ? null : _object(species);
    return FishingStartInput(
      placeContextProjected: data.containsKey('place_context'),
      photoContext: switch (data['place_context']) {
        null => false,
        'photo' => true,
        _ => throw const FormatException('Invalid place context.'),
      },
      placeName: data['place_name'] as String?,
      waterbodyId: data['waterbody_id'] as String?,
      method: data['method'] as String?,
      timezone: data['timezone'] as String?,
      language: data['language'] as String?,
      point: point('point'),
      section: point('section'),
      targetSpecies: target == null
          ? null
          : SpeciesSelection(
              speciesId: target['species_id']! as String,
              scientificName: target['scientific_name']! as String,
              catalogVersion: target['catalogue_version']! as String,
            ),
    );
  }
  final bool photoContext;
  final bool placeContextProjected;
  final String? placeName;
  final String? waterbodyId;
  final String? method;
  final String? timezone;
  final String? language;
  final GridPoint? point;
  final GridPoint? section;
  final SpeciesSelection? targetSpecies;
  static GridPoint? _point(GridPoint? value) {
    if (value == null) return null;
    if (!value.latitude.isFinite ||
        !value.longitude.isFinite ||
        value.latitude.abs() > 90 ||
        value.longitude.abs() > 180) {
      throw const FormatException('Invalid fishing point.');
    }
    return GridPoint.rounded(value.latitude, value.longitude);
  }

  Map<String, Object?> toJson() {
    Map<String, Object?>? point(GridPoint? p) => p == null
        ? null
        : {
            'latitude': p.latitude,
            'longitude': p.longitude,
            'precision': 'grid_0.01_degree',
          };
    return {
      if (photoContext || placeContextProjected)
        'place_context': photoContext ? 'photo' : null,
      'place_name': placeName,
      'point': point(this.point),
      'waterbody_id': waterbodyId,
      'section': point(section),
      'target_species': targetSpecies == null
          ? null
          : {
              'species_id': targetSpecies!.speciesId,
              'scientific_name': targetSpecies!.scientificName,
              'catalogue_version': targetSpecies!.catalogVersion,
            },
      'method': method,
      'timezone': timezone,
      'language': language,
    };
  }
}

class FishingConditionSnapshot {
  new({
    required this.status,
    Map<String, Object?>? data,
    this.cachedAt,
    Map<String, Object?>? scope,
    this.reason,
  }) : data = data == null ? null : _freeze(data),
       scope = scope == null ? null : _freeze(scope) {
    if (!const ['cached', 'no_data'].contains(status) ||
        status == 'cached' && data == null ||
        status == 'no_data' && reason == null) {
      throw const FormatException('Invalid condition snapshot.');
    }
  }
  factory fromJson(Map<String, Object?> value) => FishingConditionSnapshot(
    status: value['status']! as String,
    data: value['data'] == null ? null : _object(value['data']),
    cachedAt: value['cached_at'] == null ? null : _instant(value['cached_at']),
    scope: value['scope'] == null ? null : _object(value['scope']),
    reason: value['reason'] as String?,
  );
  final String status;
  final Map<String, Object?>? data;
  final Map<String, Object?>? scope;
  final DateTime? cachedAt;
  final String? reason;
  Map<String, Object?> toJson() => {
    'status': status,
    'data': data,
    'cached_at': cachedAt?.toUtc().toIso8601String(),
    'scope': scope,
    'reason': reason,
  };
}

class FishingInitialSnapshot {
  new({
    required this.capturedAt,
    required Map<String, FishingConditionSnapshot> sections,
  }) : sections = Map.unmodifiable(sections) {
    if (!capturedAt.isUtc ||
        sections.length != keys.length ||
        !sections.keys.toSet().containsAll(keys)) {
      throw const FormatException('Invalid fishing snapshot sections.');
    }
  }
  factory fromJson(Map<String, Object?> value) {
    if (value['schema_version'] != 'fishing-initial-conditions/v1') {
      throw const FormatException('Unknown fishing snapshot.');
    }
    return FishingInitialSnapshot(
      capturedAt: _instant(value['captured_at']),
      sections: _object(value['sections']).map(
        (key, value) =>
            MapEntry(key, FishingConditionSnapshot.fromJson(_object(value))),
      ),
    );
  }
  static const keys = [
    'weather',
    'pressure',
    'moon',
    'hydrology',
    'depths',
    'recommendation',
  ];
  final DateTime capturedAt;
  final Map<String, FishingConditionSnapshot> sections;
  Map<String, Object?> toJson() => {
    'schema_version': 'fishing-initial-conditions/v1',
    'captured_at': capturedAt.toUtc().toIso8601String(),
    'sections': sections.map((key, value) => MapEntry(key, value.toJson())),
  };
}

class FishingSession {
  const new({
    required this.id,
    required this.ownerId,
    required this.version,
    required this.startedAt,
    required this.input,
    required this.initialSnapshot,
    this.endedAt,
  });
  factory fromJson(Map<String, Object?> value) {
    if (value['schema_version'] != 'fishing-session/v1') {
      throw const FormatException('Unknown fishing session.');
    }
    if (value['id'] is! String ||
        !_uuid.hasMatch(value['id']! as String) ||
        value['owner_id'] is! String ||
        (value['owner_id'] != 'guest' &&
            !_uuid.hasMatch(value['owner_id']! as String)) ||
        value['version'] is! int ||
        (value['version']! as int) < 1) {
      throw const FormatException('Invalid fishing identity.');
    }
    final start = _instant(value['started_at']);
    final end = value['ended_at'] == null ? null : _instant(value['ended_at']);
    if (end != null && end.isBefore(start)) {
      throw const FormatException('Invalid fishing duration.');
    }
    final snapshot = FishingInitialSnapshot.fromJson(
      _object(value['initial_snapshot']),
    );
    if (snapshot.capturedAt != start) {
      throw const FormatException('Invalid snapshot time.');
    }
    return FishingSession(
      id: value['id']! as String,
      ownerId: value['owner_id']! as String,
      version: value['version']! as int,
      startedAt: start,
      endedAt: end,
      input: FishingStartInput.fromJson(_object(value['input'])),
      initialSnapshot: snapshot,
    );
  }
  final String id;
  final String ownerId;
  final int version;
  final DateTime startedAt;
  final DateTime? endedAt;
  final FishingStartInput input;
  final FishingInitialSnapshot initialSnapshot;
  String get status => endedAt == null ? 'active' : 'completed';
  int? get durationSeconds => endedAt?.difference(startedAt).inSeconds;
  Map<String, Object?> toJson() => {
    'schema_version': 'fishing-session/v1',
    'id': id,
    'owner_id': ownerId,
    'version': version,
    'started_at': startedAt.toUtc().toIso8601String(),
    'ended_at': endedAt?.toUtc().toIso8601String(),
    'input': input.toJson(),
    'initial_snapshot': initialSnapshot.toJson(),
  };
}

class FishingStartResult {
  const new({required this.session, required this.created});
  final FishingSession session;
  final bool created;
}
