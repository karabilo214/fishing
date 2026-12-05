import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';

bool noBitePromptDue(
  FishingSession session,
  List<FishingSessionEvent> events,
  DateTime now,
) =>
    session.status == 'active' &&
    !now.isBefore(session.startedAt.add(const Duration(hours: 1))) &&
    !events.any((event) => event.type == FishingEventType.bite);

class SavedNoBiteAnalysis {
  const new({
    required this.id,
    required this.owner,
    required this.sessionId,
    required this.language,
    required this.phase,
    required this.createdAt,
    this.operationId,
    this.result,
    this.errorCode,
    this.requestContext = const {},
  });

  factory fromJson(Map<String, Object?> value) {
    final created = DateTime.parse(value['created_at']! as String);
    final record = SavedNoBiteAnalysis(
      id: value['id']! as String,
      owner: value['owner']! as String,
      sessionId: value['session_id']! as String,
      language: value['language']! as String,
      phase: value['phase']! as String,
      createdAt: created,
      operationId: value['operation_id'] as String?,
      result: value['result'] as Map<String, Object?>?,
      errorCode: value['error_code'] as String?,
      requestContext:
          value['request_context'] as Map<String, Object?>? ?? const {},
    );
    final uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
    if (!uuid.hasMatch(record.id) ||
        !uuid.hasMatch(record.owner) ||
        !uuid.hasMatch(record.sessionId) ||
        record.operationId != null && !uuid.hasMatch(record.operationId!) ||
        !const ['en', 'de', 'ru', 'uk'].contains(record.language) ||
        !const [
          'waiting',
          'uncertain',
          'pending',
          'running',
          'succeeded',
          'failed',
        ].contains(record.phase) ||
        !created.isUtc ||
        (record.phase == 'succeeded') != (record.result != null)) {
      throw const FormatException('Invalid saved session analysis.');
    }
    final scope = record.requestContext;
    final body = scope['waterbody_id'];
    final point = scope['selected_point'];
    final target = scope['target_species'];
    if (scope.keys.any(
          (key) => !const [
            'waterbody_id',
            'selected_point',
            'target_species',
          ].contains(key),
        ) ||
        body != null && (body is! String || !uuid.hasMatch(body)) ||
        target != null &&
            (target is! String ||
                CastingPhotoInput.validTarget(target) == null)) {
      throw const FormatException('Invalid saved analysis context.');
    }
    if (point != null) {
      if (point is! Map<String, Object?> ||
          point.keys.any(
            (key) => !const ['latitude', 'longitude'].contains(key),
          )) {
        throw const FormatException('Invalid saved analysis point.');
      }
      for (final entry in const {'latitude': 90, 'longitude': 180}.entries) {
        final value = point[entry.key];
        if (value is! num || !value.isFinite || value.abs() > entry.value) {
          throw const FormatException('Invalid saved analysis point.');
        }
      }
    }
    record.answer;
    return record;
  }

  final String id;
  final String owner;
  final String sessionId;
  final String language;
  final String phase;
  final DateTime createdAt;
  final String? operationId;
  final Map<String, Object?>? result;
  final String? errorCode;
  final Map<String, Object?> requestContext;
  bool get pending => !const ['succeeded', 'failed'].contains(phase);
  RecommendationAnswer? get answer {
    final value = result;
    if (value == null) return null;
    if (value['session_id'] != sessionId ||
        value['language'] != language ||
        value['context_digest'] is! String ||
        !RegExp(r'^[a-f0-9]{64}$')
            .hasMatch(value['context_digest']! as String) ||
        value['quota_units'] != 1 ||
        value['source_revision'] is! String ||
        !RegExp(r'^[a-f0-9]{64}$')
            .hasMatch(value['source_revision']! as String) ||
        value['task_version'] is! String ||
        (value['task_version']! as String).isEmpty) {
      throw const FormatException('Invalid session analysis binding.');
    }
    return RecommendationAnswer.fromJson(value, taskType: 'NO_BITE_ANALYSIS');
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'owner': owner,
    'session_id': sessionId,
    'language': language,
    'phase': phase,
    'created_at': createdAt.toIso8601String(),
    'operation_id': operationId,
    'result': result,
    'error_code': errorCode,
    'request_context': requestContext,
  };
  SavedNoBiteAnalysis update({
    required String phase,
    String? operationId,
    Map<String, Object?>? result,
    String? errorCode,
  }) => SavedNoBiteAnalysis(
    id: id,
    owner: owner,
    sessionId: sessionId,
    language: language,
    createdAt: createdAt,
    phase: phase,
    operationId: operationId ?? this.operationId,
    result: result,
    errorCode: errorCode,
    requestContext: requestContext,
  );
}
