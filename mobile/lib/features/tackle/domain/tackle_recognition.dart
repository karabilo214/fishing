import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:fishtactix/features/tackle/domain/tackle_item.dart';

class TackleRecognitionAnswer {
  const new({
    required this.proposed,
    required this.advice,
    required this.status,
    required this.warnings,
    required this.missing,
    required this.checkedAt,
    required this.quotaUnits,
  });
  factory fromJson(
    Map<String, Object?> result, {
    required String mediaId,
    required String sourceSha256,
  }) {
    final raw = result['recognition'];
    if (raw is! Map<String, Object?> ||
        raw['schema_version'] != 'ai-tackle-recognition-output/v1' ||
        raw['task_type'] != 'TACKLE_RECOGNITION' ||
        result['media_id'] != mediaId ||
        result['source_sha256'] != sourceSha256 ||
        result['task_version'] is! String ||
        !const ['ok', 'partial', 'unavailable'].contains(raw['status']) ||
        !const [
          'complete',
          'partial',
          'insufficient',
        ].contains(raw['data_quality']) ||
        !const [0, 1].contains(result['quota_units'])) {
      throw const FormatException('Invalid recognition result.');
    }
    final checked = DateTime.tryParse(result['checked_at'] as String? ?? '');
    if (checked == null || !checked.isUtc) {
      throw const FormatException('Invalid recognition time.');
    }
    final proposed = raw['proposed_fields'];
    if (proposed != null) {
      if (proposed is! Map<String, Object?> ||
          proposed.length != fields.length ||
          !fields.every(proposed.containsKey)) {
        throw const FormatException('Invalid proposed fields.');
      }
      for (final entry in proposed.entries) {
        final value = entry.value;
        if (value == null) continue;
        if (entry.key == 'length_m' || entry.key == 'weight_kg') {
          if (value is! num || !value.isFinite || value < 0) {
            throw const FormatException('Invalid proposed measurement.');
          }
        } else if (value is! String ||
            value.length > 255 ||
            value.trim().isEmpty) {
          throw const FormatException('Invalid proposed text.');
        }
      }
      final category = proposed['category'];
      if (category != null &&
          !TackleCategory.values.any((value) => value.name == category)) {
        throw const FormatException('Invalid proposed category.');
      }
    }
    if (raw['status'] == 'unavailable' && proposed != null) {
      throw const FormatException('Unavailable proposal must be empty.');
    }
    final items = raw['recommendations'];
    if (items is! List<Object?>) {
      throw const FormatException('Invalid recognition explanations.');
    }
    final advice = <RecommendationAdvice>[];
    for (final item in items) {
      if (item is! Map<String, Object?> ||
          item['title'] is! String ||
          item['reason'] is! String) {
        throw const FormatException('Invalid recognition explanation.');
      }
      final confidence = item['confidence'];
      if (confidence != null &&
          (confidence is! num ||
              !confidence.isFinite ||
              confidence < 0 ||
              confidence > 1)) {
        throw const FormatException('Invalid recognition confidence.');
      }
      advice.add(
        RecommendationAdvice(
          title: item['title']! as String,
          reason: item['reason']! as String,
          warnings: strings(item['warnings']),
          confidence: (confidence as num?)?.toDouble(),
        ),
      );
    }
    return TackleRecognitionAnswer(
      proposed: proposed == null
          ? null
          : Map.unmodifiable(proposed as Map<String, Object?>),
      advice: List.unmodifiable(advice),
      status: raw['status']! as String,
      warnings: [
        ...strings(result['warnings']),
        ...strings(raw['warnings'] ?? <String>[]),
      ],
      missing: strings(raw['missing_data']),
      checkedAt: checked,
      quotaUnits: result['quota_units']! as int,
    );
  }
  static const fields = [
    'category',
    'name',
    'type',
    'color',
    'length_m',
    'weight_kg',
    'size',
    'material',
    'manufacturer',
    'model',
  ];
  final Map<String, Object?>? proposed;
  final List<RecommendationAdvice> advice;
  final String status;
  final List<String> warnings;
  final List<String> missing;
  final DateTime checkedAt;
  final int quotaUnits;
  static List<String> strings(Object? value) {
    if (value is! List<Object?> || value.any((item) => item is! String)) {
      throw const FormatException('Invalid recognition text list.');
    }
    return List.unmodifiable(value.cast<String>());
  }
}

class SavedTackleRecognition {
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
  });
  factory fromJson(String id, String owner, Map<String, Object?> data) {
    final uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
    final media = data['media_id'];
    final sha = data['source_sha256'];
    final language = data['language'];
    final phase = data['phase'];
    final operation = data['operation_id'];
    final result = data['result'];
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
    final value = SavedTackleRecognition(
      id: id,
      owner: owner,
      mediaId: data['media_id']! as String,
      sourceSha256: data['source_sha256']! as String,
      language: data['language']! as String,
      phase: data['phase']! as String,
      operationId: data['operation_id'] as String?,
      errorCode: data['error_code'] as String?,
      result: data['result'] as Map<String, Object?>?,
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
  bool get pending => const [
    'waiting',
    'uncertain',
    'pending',
    'queued',
    'running',
  ].contains(phase);
  TackleRecognitionAnswer? get answer => result == null
      ? null
      : TackleRecognitionAnswer.fromJson(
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
  };
}

/// A user-confirmed selection of fields; values are reread from SQLite.
class TackleRecognitionSelection {
  const new({
    required this.requestId,
    required this.fields,
    this.attachPhoto = false,
  });
  final String requestId;
  final Set<String> fields;
  final bool attachPhoto;
}
