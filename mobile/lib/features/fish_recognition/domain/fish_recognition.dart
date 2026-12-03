import 'package:fishtactix/features/tackle/domain/tackle_recognition.dart'
    show TackleRecognitionAnswer;

class FishReference {
  const new(this.description, this.lengthM);
  factory fromJson(Map<String, Object?> data) {
    final description = data['description'];
    final length = data['length_m'];
    if (data.length != 2 ||
        description is! String ||
        description.trim().isEmpty ||
        description.length > 255 ||
        length is! num ||
        !length.isFinite ||
        length <= 0) {
      throw const FormatException('Invalid reference.');
    }
    return FishReference(description, length.toDouble());
  }
  final String description;
  final double lengthM;
  Map<String, Object?> toJson() => {
    'description': description,
    'length_m': lengthM,
  };
}

class FishRecognitionAnswer {
  new(this.result, {required String mediaId, required String sourceSha256}) {
    if (result['media_id'] != mediaId ||
        result['source_sha256'] != sourceSha256 ||
        result['quota_units'] != 1 ||
        result['checked_at'] is! String) {
      throw const FormatException('Invalid fish source.');
    }
    final raw = result['recognition'];
    if (raw is! Map<String, Object?> ||
        raw['schema_version'] != 'ai-fish-recognition-output/v1' ||
        raw['task_type'] != 'FISH_RECOGNITION') {
      throw const FormatException('Invalid fish answer.');
    }
    // Reuse the validated standard v2 envelope without accepting tackle fields.
    TackleRecognitionAnswer.fromJson(
      {
        ...result,
        'recognition': {
          ...raw,
          'schema_version': 'ai-tackle-recognition-output/v1',
          'task_type': 'TACKLE_RECOGNITION',
          'proposed_fields': null,
        },
      },
      mediaId: mediaId,
      sourceSha256: sourceSha256,
    );
    if (raw.containsKey('proposed_fields')) {
      throw const FormatException('Foreign proposed fields.');
    }
    identification(raw['identification']);
    final alternatives = raw['alternatives'];
    if (alternatives is! List<Object?> || alternatives.length > 16) {
      throw const FormatException('Invalid alternatives.');
    }
    for (final item in alternatives) {
      if (item == null) throw const FormatException('Invalid alternative.');
      identification(item);
    }
    range(raw['length'], 'lower_m', 'upper_m');
    range(raw['weight'], 'lower_kg', 'upper_kg');
    if (raw['status'] == 'unavailable' &&
        (raw['identification'] != null ||
            alternatives.isNotEmpty ||
            raw['length'] != null ||
            raw['weight'] != null)) {
      throw const FormatException('Unavailable fish result.');
    }
    final resolved = result['resolved_species'];
    if (resolved is! Map<String, Object?> ||
        resolved['catalogue_version'] is! String ||
        !RegExp(r'^[0-9a-f]{64}$')
            .hasMatch(resolved['catalogue_version']! as String)) {
      throw const FormatException('Invalid species resolution.');
    }
    void match(Object? value) {
      if (value == null) return;
      if (value is! Map<String, Object?> ||
          value['scientific_name'] is! String ||
          !const ['exact', 'unmatched'].contains(value['match_status']) ||
          (value['match_status'] == 'exact' &&
              (value['species_id'] is! String ||
                  !RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
                      .hasMatch(value['species_id']! as String))) ||
          (value['match_status'] == 'unmatched' &&
              value['species_id'] != null)) {
        throw const FormatException('Invalid species match.');
      }
    }

    match(resolved['identification']);
    final matches = resolved['alternatives'];
    if (matches is! List<Object?> || matches.length != alternatives.length) {
      throw const FormatException('Invalid species alternatives.');
    }
    if (matches.any((m) => m == null)) {
      throw const FormatException('Missing alternative resolution.');
    }
    matches.forEach(match);
    final main = raw['identification'];
    final mainMatch = resolved['identification'];
    if ((main == null) != (mainMatch == null) ||
        main is Map<String, Object?> &&
            (mainMatch! as Map<String, Object?>)['scientific_name'] !=
                main['scientific_name']) {
      throw const FormatException('Mismatched species resolution.');
    }
    for (var i = 0; i < alternatives.length; i++) {
      if ((matches[i]! as Map<String, Object?>)['scientific_name'] !=
          (alternatives[i]! as Map<String, Object?>)['scientific_name']) {
        throw const FormatException('Mismatched alternative.');
      }
    }
    final legality = result['legality'];
    if (legality is! Map<String, Object?> ||
        legality['status'] != 'unknown' ||
        legality['reason'] != 'rules_unavailable') {
      throw const FormatException('Invalid legality.');
    }
  }
  factory fromJson(
    Map<String, Object?> result, {
    required String mediaId,
    required String sourceSha256,
  }) => FishRecognitionAnswer(
    result,
    mediaId: mediaId,
    sourceSha256: sourceSha256,
  );
  final Map<String, Object?> result;
  Map<String, Object?> get raw =>
      result['recognition']! as Map<String, Object?>;
  static void confidence(Object? value) {
    if (value != null &&
        (value is! num || !value.isFinite || value < 0 || value > 1)) {
      throw const FormatException('Invalid confidence.');
    }
  }

  static void identification(Object? value) {
    if (value == null) return;
    if (value is! Map<String, Object?> ||
        value.length != 3 ||
        !value.containsKey('confidence') ||
        value['scientific_name'] is! String ||
        (value['scientific_name']! as String).trim().isEmpty ||
        value['visible_features'] is! List<Object?> ||
        !(value['visible_features']! as List).every((e) => e is String)) {
      throw const FormatException('Invalid fish identity.');
    }
    confidence(value['confidence']);
  }

  static void range(Object? value, String lower, String upper) {
    if (value == null) return;
    if (value is! Map<String, Object?> ||
        value.length != 4 ||
        !value.containsKey('confidence') ||
        value[lower] is! num ||
        value[upper] is! num ||
        !(value[lower]! as num).isFinite ||
        !(value[upper]! as num).isFinite ||
        (value[lower]! as num) < 0 ||
        (value[upper]! as num) <= (value[lower]! as num) ||
        value['reason'] is! String) {
      throw const FormatException('Invalid fish range.');
    }
    confidence(value['confidence']);
  }
}

class SavedFishRecognition {
  new({
    required this.id,
    required this.owner,
    required this.mediaId,
    required this.sourceSha256,
    required this.language,
    required this.phase,
    this.operationId,
    this.errorCode,
    this.result,
    this.reference,
  });
  factory fromJson(String id, String owner, Map<String, Object?> data) {
    final uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
    final media = data['media_id'];
    final sha = data['source_sha256'];
    final language = data['language'];
    final phase = data['phase'];
    final operation = data['operation_id'];
    final result = data['result'];
    final reference = data['reference'];
    if (reference != null) {
      FishReference.fromJson(reference as Map<String, Object?>);
    }
    if (!uuid.hasMatch(id) ||
        !uuid.hasMatch(owner) ||
        media is! String ||
        !uuid.hasMatch(media) ||
        sha is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) ||
        !const ['en', 'de', 'ru', 'uk'].contains(language) ||
        !const [
          'waiting',
          'uncertain',
          'pending',
          'queued',
          'running',
          'succeeded',
          'failed',
        ].contains(phase) ||
        operation != null &&
            (operation is! String || !uuid.hasMatch(operation)) ||
        (phase == 'succeeded') != (result != null) ||
        phase == 'succeeded' && operation == null) {
      throw const FormatException('Invalid saved recognition identity.');
    }
    final value = SavedFishRecognition(
      id: id,
      owner: owner,
      mediaId: data['media_id']! as String,
      sourceSha256: data['source_sha256']! as String,
      language: data['language']! as String,
      phase: data['phase']! as String,
      operationId: data['operation_id'] as String?,
      errorCode: data['error_code'] as String?,
      result: data['result'] as Map<String, Object?>?,
      reference: reference as Map<String, Object?>?,
    );
    if (value.result != null) value.answer;
    return value;
  }
  final String id;
  final String owner;
  final String mediaId;
  final String sourceSha256;
  final String language;
  final String phase;
  final String? operationId;
  final String? errorCode;
  final Map<String, Object?>? result;
  final Map<String, Object?>? reference;
  bool get pending => const [
    'waiting',
    'uncertain',
    'pending',
    'queued',
    'running',
  ].contains(phase);
  FishRecognitionAnswer? get answer => result == null
      ? null
      : FishRecognitionAnswer.fromJson(
          result!,
          mediaId: mediaId,
          sourceSha256: sourceSha256,
        );
  Map<String, Object?> toJson() => {
    'media_id': mediaId,
    'source_sha256': sourceSha256,
    'language': language,
    'phase': phase,
    'operation_id': operationId,
    'error_code': errorCode,
    'result': result,
    'reference': reference,
  };
}
