import 'dart:convert';

final _catchUuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
final _catchSha = RegExp(r'^[0-9a-f]{64}$');
Map<String, Object?> catchObject(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const FormatException('Invalid catch record.');
  }
  return value;
}

DateTime catchInstant(Object? value) {
  if (value is! String) throw const FormatException('Invalid catch instant.');
  final time = DateTime.tryParse(value);
  if (time == null || !time.isUtc) {
    throw const FormatException('Invalid catch instant.');
  }
  return time;
}

Object? _frozen(Object? value) => value is Map<String, Object?>
    ? Map<String, Object?>.unmodifiable(
        value.map((key, value) => MapEntry(key, _frozen(value))),
      )
    : value is List<Object?>
    ? List<Object?>.unmodifiable(value.map(_frozen))
    : value;
void _positive(double? value) {
  if (value != null && (!value.isFinite || value <= 0)) {
    throw const FormatException('Invalid actual measurement.');
  }
}

void _ids(List<String> values) {
  if (values.toSet().length != values.length ||
      values.any((id) => !_catchUuid.hasMatch(id))) {
    throw const FormatException('Invalid catch reference.');
  }
}

class CatchSpecies {
  new({required this.scientificName, this.speciesId, this.catalogueVersion}) {
    if (scientificName.trim().isEmpty ||
        scientificName.length > 255 ||
        speciesId != null && !_catchUuid.hasMatch(speciesId!) ||
        catalogueVersion != null && !_catchSha.hasMatch(catalogueVersion!) ||
        speciesId != null && catalogueVersion == null) {
      throw const FormatException('Invalid catch identification.');
    }
  }
  factory fromJson(Map<String, Object?> data) => CatchSpecies(
    scientificName: data['scientific_name']! as String,
    speciesId: data['species_id'] as String?,
    catalogueVersion: data['catalogue_version'] as String?,
  );
  final String scientificName;
  final String? speciesId;
  final String? catalogueVersion;
  Map<String, Object?> toJson() => {
    'scientific_name': scientificName,
    'species_id': speciesId,
    'catalogue_version': catalogueVersion,
  };
}

class CatchOutcomes {
  new({required this.retained, required this.released, required this.unknown}) {
    if (retained < 0 || released < 0 || unknown < 0) {
      throw const FormatException('Invalid catch outcomes.');
    }
  }
  factory fromJson(Map<String, Object?> data) => CatchOutcomes(
    retained: data['retained']! as int,
    released: data['released']! as int,
    unknown: data['unknown']! as int,
  );
  final int retained;
  final int released;
  final int unknown;
  int get sum => retained + released + unknown;
  Map<String, Object?> toJson() => {
    'retained': retained,
    'released': released,
    'unknown': unknown,
  };
}

class CatchIndividualActual {
  new({
    required this.id,
    this.actualLengthM,
    this.actualWeightKg,
    this.lengthType,
  }) {
    if (!_catchUuid.hasMatch(id) ||
        actualLengthM == null && actualWeightKg == null ||
        lengthType != null && !const ['TL', 'FL', 'SL'].contains(lengthType)) {
      throw const FormatException('Invalid individual actual record.');
    }
    _positive(actualLengthM);
    _positive(actualWeightKg);
  }
  factory fromJson(Map<String, Object?> data) => CatchIndividualActual(
    id: data['id']! as String,
    actualLengthM: (data['actual_length_m'] as num?)?.toDouble(),
    actualWeightKg: (data['actual_weight_kg'] as num?)?.toDouble(),
    lengthType: data['length_type'] as String?,
  );
  final String id;
  final double? actualLengthM;
  final double? actualWeightKg;
  final String? lengthType;
  Map<String, Object?> toJson() => {
    'id': id,
    'actual_length_m': actualLengthM,
    'actual_weight_kg': actualWeightKg,
    'length_type': lengthType,
  };
}

class CatchDetailsInput {
  new({
    this.species,
    this.quantity,
    this.outcomes,
    this.groupTotalWeightKg,
    List<CatchIndividualActual> individuals = const [],
    this.caughtAt,
    List<String> photoIds = const [],
    List<String> tackleIds = const [],
    this.notes,
  }) : individuals = List.unmodifiable(individuals),
       photoIds = List.unmodifiable(photoIds),
       tackleIds = List.unmodifiable(tackleIds) {
    if (quantity != null &&
            (quantity! < 1 ||
                outcomes != null && outcomes!.sum != quantity ||
                individuals.length > quantity!) ||
        individuals.map((row) => row.id).toSet().length != individuals.length ||
        caughtAt != null && !caughtAt!.isUtc ||
        notes != null && notes!.length > 10000) {
      throw const FormatException('Invalid catch details.');
    }
    _positive(groupTotalWeightKg);
    _ids(photoIds);
    _ids(tackleIds);
  }
  factory fromJson(Map<String, Object?> data) => CatchDetailsInput(
    species: data['species'] == null
        ? null
        : CatchSpecies.fromJson(catchObject(data['species'])),
    quantity: data['quantity'] as int?,
    outcomes: data['outcomes'] == null
        ? null
        : CatchOutcomes.fromJson(catchObject(data['outcomes'])),
    groupTotalWeightKg: (data['group_total_weight_kg'] as num?)?.toDouble(),
    individuals: [
      for (final raw in data['individuals']! as List<Object?>)
        CatchIndividualActual.fromJson(catchObject(raw)),
    ],
    caughtAt: data['caught_at'] == null
        ? null
        : catchInstant(data['caught_at']),
    photoIds: (data['photo_ids']! as List<Object?>).cast<String>(),
    tackleIds: (data['tackle_ids']! as List<Object?>).cast<String>(),
    notes: data['notes'] as String?,
  );
  final CatchSpecies? species;
  final int? quantity;
  final CatchOutcomes? outcomes;
  final double? groupTotalWeightKg;
  final List<CatchIndividualActual> individuals;
  final DateTime? caughtAt;
  final List<String> photoIds;
  final List<String> tackleIds;
  final String? notes;
  Map<String, Object?> toJson() => {
    'species': species?.toJson(),
    'quantity': quantity,
    'outcomes': outcomes?.toJson(),
    'group_total_weight_kg': groupTotalWeightKg,
    'individuals': individuals.map((row) => row.toJson()).toList(),
    'caught_at': caughtAt?.toIso8601String(),
    'photo_ids': photoIds,
    'tackle_ids': tackleIds,
    'notes': notes,
  };
}

class CatchPhotoBinding {
  new({
    required this.mediaId,
    required this.localProcessedSha256,
    this.canonicalSourceSha256,
  }) {
    if (!_catchUuid.hasMatch(mediaId) ||
        !_catchSha.hasMatch(localProcessedSha256) ||
        canonicalSourceSha256 != null &&
            !_catchSha.hasMatch(canonicalSourceSha256!)) {
      throw const FormatException('Invalid catch photo binding.');
    }
  }
  factory fromJson(Map<String, Object?> data) => CatchPhotoBinding(
    mediaId: data['media_id']! as String,
    localProcessedSha256: data['local_processed_sha256']! as String,
    canonicalSourceSha256: data['canonical_source_sha256'] as String?,
  );
  final String mediaId;
  final String localProcessedSha256;
  final String? canonicalSourceSha256;
  Map<String, Object?> toJson() => {
    'media_id': mediaId,
    'local_processed_sha256': localProcessedSha256,
    'canonical_source_sha256': canonicalSourceSha256,
  };
}

class CatchRecognitionRef {
  const new({
    required this.recognitionId,
    required this.expectedRecognitionSha256,
    required this.expectedReviewSha256,
  });
  final String recognitionId;
  final String expectedRecognitionSha256;
  final String expectedReviewSha256;
  Map<String, Object?> toJson() => {
    'recognition_id': recognitionId,
    'recognition_sha256': expectedRecognitionSha256,
    'review_sha256': expectedReviewSha256,
  };
}

class CatchAiSnapshot {
  new(Map<String, Object?> value)
    : data = _frozen(jsonDecode(jsonEncode(value)))! as Map<String, Object?> {
    if (data['schema_version'] != 'catch-ai-snapshot/v1' ||
        !_catchUuid.hasMatch(mediaId) ||
        !_catchSha.hasMatch(sourceSha256) ||
        !_catchUuid.hasMatch(recognitionId)) {
      throw const FormatException('Invalid catch recognition provenance.');
    }
    catchInstant(data['checked_at']);
    catchInstant(data['confirmed_at']);
    if (taskVersion.trim().isEmpty ||
        !_catchSha.hasMatch(data['recognition_sha256']! as String) ||
        !_catchSha.hasMatch(data['review_sha256']! as String)) {
      throw const FormatException('Invalid recognition receipt.');
    }
    for (final entry in [
      (lengthRange, 'lower_m', 'upper_m'),
      (weightRange, 'lower_kg', 'upper_kg'),
    ]) {
      final range = entry.$1;
      if (range == null) continue;
      final lower = range[entry.$2];
      final upper = range[entry.$3];
      final confidence = range['confidence'];
      if (lower is! num ||
          upper is! num ||
          !lower.isFinite ||
          !upper.isFinite ||
          lower < 0 ||
          lower >= upper ||
          confidence != null &&
              (confidence is! num ||
                  !confidence.isFinite ||
                  confidence < 0 ||
                  confidence > 1) ||
          range['reason'] is! String) {
        throw const FormatException('Invalid recognition range.');
      }
    }
  }
  final Map<String, Object?> data;
  String get recognitionId => data['recognition_id']! as String;
  String get mediaId => data['media_id']! as String;
  String get sourceSha256 => data['source_sha256']! as String;
  String get taskVersion => data['task_version']! as String;
  DateTime get checkedAt => catchInstant(data['checked_at']);
  DateTime get confirmedAt => catchInstant(data['confirmed_at']);
  Map<String, Object?>? get lengthRange =>
      data['length'] == null ? null : catchObject(data['length']);
  Map<String, Object?>? get weightRange =>
      data['weight'] == null ? null : catchObject(data['weight']);
}

class CatchRecognitionSelection {
  const new({required this.ref, required this.snapshot});
  final CatchRecognitionRef ref;
  final CatchAiSnapshot snapshot;
}

class FishingCatchDetails {
  new({
    required this.ownerId,
    required this.sessionId,
    required this.eventId,
    required this.version,
    required this.input,
    required this.createdAt,
    required this.updatedAt,
    required this.initialSaveFingerprint,
    this.deleted = false,
    this.aiSnapshot,
    List<Map<String, Object?>> tackleSnapshots = const [],
    List<CatchPhotoBinding> photoBindings = const [],
  }) : tackleSnapshots = List.unmodifiable(
         tackleSnapshots.map((row) => _frozen(row)! as Map<String, Object?>),
       ),
       photoBindings = List.unmodifiable(photoBindings) {
    if (ownerId != 'guest' && !_catchUuid.hasMatch(ownerId) ||
        !_catchUuid.hasMatch(sessionId) ||
        !_catchUuid.hasMatch(eventId) ||
        version < 1 ||
        !createdAt.isUtc ||
        !updatedAt.isUtc ||
        updatedAt.isBefore(createdAt)) {
      throw const FormatException('Invalid catch identity.');
    }
  }
  factory fromJson(Map<String, Object?> data) {
    if (data['schema_version'] != 'local-catch-details/v1') {
      throw const FormatException('Unknown catch detail.');
    }
    return FishingCatchDetails(
      ownerId: data['owner_id']! as String,
      sessionId: data['session_id']! as String,
      eventId: data['event_id']! as String,
      version: data['version']! as int,
      input: CatchDetailsInput.fromJson(catchObject(data['input'])),
      createdAt: catchInstant(data['created_at']),
      updatedAt: catchInstant(data['updated_at']),
      deleted: data['deleted']! as bool,
      aiSnapshot: data['ai_snapshot'] == null
          ? null
          : CatchAiSnapshot(catchObject(data['ai_snapshot'])),
      tackleSnapshots: [
        for (final row in data['tackle_snapshots']! as List<Object?>)
          catchObject(row),
      ],
      photoBindings: [
        for (final row in data['photo_bindings']! as List<Object?>)
          CatchPhotoBinding.fromJson(catchObject(row)),
      ],
      initialSaveFingerprint: data['initial_save_fingerprint']! as String,
    );
  }
  final String ownerId;
  final String sessionId;
  final String eventId;
  final String initialSaveFingerprint;
  String get id => eventId;
  final int version;
  final CatchDetailsInput input;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool deleted;
  final CatchAiSnapshot? aiSnapshot;
  final List<Map<String, Object?>> tackleSnapshots;
  final List<CatchPhotoBinding> photoBindings;
  Map<String, Object?> toJson() => {
    'schema_version': 'local-catch-details/v1',
    'owner_id': ownerId,
    'session_id': sessionId,
    'event_id': eventId,
    'version': version,
    'input': input.toJson(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'deleted': deleted,
    'ai_snapshot': aiSnapshot?.data,
    'tackle_snapshots': tackleSnapshots,
    'photo_bindings': photoBindings.map((row) => row.toJson()).toList(),
    'initial_save_fingerprint': initialSaveFingerprint,
  };
}

enum CatchSaveStatus {
  saved,
  conflict,
  unavailable,
  eventDeleted,
  referencesUnavailable,
}

class CatchSaveResult {
  const new(this.status, {this.details});
  final CatchSaveStatus status;
  final FishingCatchDetails? details;
  bool get saved => status == CatchSaveStatus.saved;
}
