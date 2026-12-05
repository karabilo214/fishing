import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation_feedback.dart'
    show feedbackIds;

class PlacePhotoFinding {
  const new({
    required this.kind,
    required this.cells,
    required this.text,
    required this.confidence,
  });
  final String kind;
  final List<String> cells;
  final String text;
  final double? confidence;
}

class PlacePhotoAnswer {
  const new({
    required this.findings,
    required this.advice,
    required this.missing,
    required this.warnings,
    required this.checkedAt,
    required this.status,
    this.feedbackTargets = const [],
    this.selectedZone,
  });
  factory fromJson(
    Map<String, Object?> result, {
    required String mediaId,
    required String sourceSha256,
    CastingPhotoInput? casting,
  }) {
    final raw = result['analysis'];
    final version = raw is Map<String, Object?> ? raw['schema_version'] : null;
    final castingVersion = version == 'ai-place-photo-analysis-output/v2';
    if (raw is! Map<String, Object?> ||
        !castingVersion && version != 'ai-place-photo-analysis-output/v1' ||
        raw['task_type'] != 'PHOTO_ANALYSIS' ||
        result['media_id'] != mediaId ||
        result['source_sha256'] != sourceSha256 ||
        result['grid'] != 'frame-grid-3x3/v1' ||
        result['task_version'] is! String ||
        (result['task_version']! as String).isEmpty ||
        result['quota_units'] != 1 ||
        !const ['ok', 'partial', 'unavailable'].contains(raw['status']) ||
        !const [
          'complete',
          'partial',
          'insufficient',
        ].contains(raw['data_quality'])) {
      throw const FormatException('Invalid place photo analysis.');
    }
    final checkedText = result['checked_at'];
    final checked = checkedText is String
        ? DateTime.tryParse(checkedText)
        : null;
    if (checked == null || !checked.isUtc) {
      throw const FormatException('Invalid analysis time.');
    }
    keys(raw, [
      'schema_version',
      'task_type',
      'status',
      'data_quality',
      'recommendations',
      'missing_data',
      'valid_until',
      'fact_claims',
      'findings',
      if (castingVersion) 'selected_casting_candidate',
    ]);
    final chosen = raw['selected_casting_candidate'];
    CastingPhotoZone? selectedZone;
    if (chosen != null) {
      final id = chosen is String
          ? RegExp(r'^zone_([1-9][0-9]?)$').firstMatch(chosen)
          : null;
      final index = id == null ? null : int.parse(id[1]!) - 1;
      selectedZone = casting?.selected(index);
      if (selectedZone == null || raw['status'] == 'unavailable') {
        throw const FormatException('Invalid casting zone selection.');
      }
    }
    final findings = raw['findings'];
    final advice = raw['recommendations'];
    if (findings is! List<Object?> ||
        findings.length > 100 ||
        advice is! List<Object?> ||
        advice.length > 100) {
      throw const FormatException('Invalid analysis findings.');
    }
    final parsed = <PlacePhotoFinding>[];
    for (final finding in findings) {
      if (finding is! Map<String, Object?> ||
          !const ['observation', 'assumption'].contains(finding['kind'])) {
        throw const FormatException('Invalid finding kind.');
      }
      keys(finding, const ['kind', 'cells', 'text', 'confidence']);
      final cells = strings(finding['cells'], maxLength: 2, maxItems: 9);
      if (cells.isEmpty ||
          cells.toSet().length != cells.length ||
          cells.any((cell) => !RegExp(r'^[ABC][123]$').hasMatch(cell))) {
        throw const FormatException('Invalid frame cell.');
      }
      parsed.add(
        PlacePhotoFinding(
          kind: finding['kind']! as String,
          cells: cells,
          text: text(finding['text'], 5000),
          confidence: confidence(finding['confidence']),
        ),
      );
    }
    final parsedAdvice =
        <({String title, String reason, List<String> warnings})>[];
    for (final item in advice) {
      if (item is! Map<String, Object?>) {
        throw const FormatException('Invalid analysis advice.');
      }
      keys(item, const [
        'id',
        'title',
        'reason',
        'confidence',
        'source_ids',
        'tackle_ids',
        'zone_ids',
        'warnings',
        'fact_claim_ids',
      ]);
      text(item['id'], 256);
      confidence(item['confidence']);
      for (final key in [
        'source_ids',
        'tackle_ids',
        'zone_ids',
        'fact_claim_ids',
      ]) {
        strings(item[key]);
      }
      parsedAdvice.add((
        title: text(item['title'], 512),
        reason: text(item['reason'], 16000),
        warnings: strings(item['warnings'], maxLength: 4096, maxItems: 100),
      ));
    }
    final claims = raw['fact_claims'];
    if (claims is! List<Object?> || claims.length > 500) {
      throw const FormatException('Invalid analysis fact claims.');
    }
    for (final claim in claims) {
      if (claim is! Map<String, Object?>) {
        throw const FormatException('Invalid analysis fact claim.');
      }
      keys(claim, const ['id', 'section', 'path', 'value', 'source_ids']);
      text(claim['id'], 256);
      text(claim['section'], 64);
      final path = claim['path'];
      if (path is! String ||
          path.length > 2048 ||
          !RegExp(r'^(?:/(?:[^~/]|~[01])*)*$').hasMatch(path)) {
        throw const FormatException('Invalid fact claim path.');
      }
      if (strings(claim['source_ids']).isEmpty) {
        throw const FormatException('Missing fact source.');
      }
    }
    if (raw['valid_until'] != null) {
      throw const FormatException('Invalid analysis expiry.');
    }
    final missing = strings(raw['missing_data']);
    if (raw['status'] == 'unavailable' &&
            (findings.isNotEmpty || advice.isNotEmpty) ||
        (raw['status'] == 'ok' || raw['data_quality'] == 'complete') &&
            missing.isNotEmpty) {
      throw const FormatException('Inconsistent analysis status.');
    }
    return PlacePhotoAnswer(
      findings: parsed,
      advice: parsedAdvice,
      missing: missing,
      warnings: strings(result['warnings'], maxLength: 4096, maxItems: 100),
      checkedAt: checked,
      status: raw['status']! as String,
      feedbackTargets: feedbackIds(result, advice.length),
      selectedZone: selectedZone,
    );
  }

  final List<String?> feedbackTargets;
  final CastingPhotoZone? selectedZone;
  final List<PlacePhotoFinding> findings;
  final List<({String title, String reason, List<String> warnings})> advice;
  final List<String> missing;
  final List<String> warnings;
  final DateTime checkedAt;
  final String status;

  static void keys(Map<String, Object?> value, List<String> expected) {
    if (value.length != expected.length || !expected.every(value.containsKey)) {
      throw const FormatException('Invalid analysis fields.');
    }
  }

  static String text(Object? value, int maxLength) {
    if (value is! String || value.trim().isEmpty || value.length > maxLength) {
      throw const FormatException('Invalid analysis text.');
    }
    return value;
  }

  static List<String> strings(
    Object? value, {
    int maxLength = 256,
    int maxItems = 1000,
  }) {
    if (value is! List<Object?> || value.length > maxItems) {
      throw const FormatException('Invalid analysis text list.');
    }
    return [for (final item in value) text(item, maxLength)];
  }

  static double? confidence(Object? value) {
    if (value == null) return null;
    if (value is! num || !value.isFinite || value < 0 || value > 1) {
      throw const FormatException('Invalid finding confidence.');
    }
    return value.toDouble();
  }
}

class SavedPlacePhotoAnalysis {
  const new({
    required this.id,
    required this.owner,
    required this.mediaId,
    required this.sourceSha256,
    required this.language,
    required this.phase,
    required this.photoLinkId,
    required this.photoLinkVersion,
    required this.sessionId,
    required this.localSha256,
    this.waterbodyId,
    this.operationId,
    this.errorCode,
    this.result,
    this.casting,
  });
  factory fromJson(String id, String owner, Map<String, Object?> data) {
    final uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
    for (final value in [
      id,
      owner,
      data['media_id'],
      data['photo_link_id'],
      data['session_id'],
    ]) {
      if (value is! String || !uuid.hasMatch(value)) {
        throw const FormatException('Invalid saved analysis identity.');
      }
    }
    for (final value in [data['source_sha256'], data['local_sha256']]) {
      if (value is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(value)) {
        throw const FormatException('Invalid saved analysis source.');
      }
    }
    final operation = data['operation_id'];
    final body = data['waterbody_id'];
    final version = data['photo_link_version'];
    if (!const ['en', 'de', 'ru', 'uk'].contains(data['language']) ||
        !const [
          'waiting',
          'uncertain',
          'pending',
          'running',
          'succeeded',
          'failed',
        ].contains(data['phase']) ||
        operation != null &&
            (operation is! String || !uuid.hasMatch(operation)) ||
        body != null && (body is! String || !uuid.hasMatch(body)) ||
        version is! int ||
        version < 1 ||
        (data['phase'] == 'succeeded') != (data['result'] != null) ||
        data['phase'] == 'succeeded' && operation == null) {
      throw const FormatException('Invalid saved analysis state.');
    }
    final value = SavedPlacePhotoAnalysis(
      id: id,
      owner: owner,
      mediaId: data['media_id']! as String,
      sourceSha256: data['source_sha256']! as String,
      localSha256: data['local_sha256']! as String,
      language: data['language']! as String,
      phase: data['phase']! as String,
      photoLinkId: data['photo_link_id']! as String,
      photoLinkVersion: version,
      sessionId: data['session_id']! as String,
      waterbodyId: body as String?,
      operationId: operation as String?,
      errorCode: data['error_code'] as String?,
      result: data['result'] as Map<String, Object?>?,
      casting: data['casting'] == null
          ? null
          : CastingPhotoInput.fromJson(
              data['casting']! as Map<String, Object?>,
            ),
    );
    if (value.result != null) value.answer;
    return value;
  }
  final String id;
  final String owner;
  final String mediaId;
  final String sourceSha256;
  final String localSha256;
  final String language;
  final String phase;
  final String photoLinkId;
  final int photoLinkVersion;
  final String sessionId;
  final String? waterbodyId;
  final String? operationId;
  final String? errorCode;
  final Map<String, Object?>? result;
  final CastingPhotoInput? casting;
  bool get pending =>
      const ['waiting', 'uncertain', 'pending', 'running'].contains(phase);
  PlacePhotoAnswer? get answer => result == null
      ? null
      : PlacePhotoAnswer.fromJson(
          result!,
          mediaId: mediaId,
          sourceSha256: sourceSha256,
          casting: casting,
        );
  SavedPlacePhotoAnalysis update({
    required String phase,
    String? operationId,
    String? errorCode,
    Map<String, Object?>? result,
  }) => SavedPlacePhotoAnalysis(
    id: id,
    owner: owner,
    mediaId: mediaId,
    sourceSha256: sourceSha256,
    localSha256: localSha256,
    language: language,
    photoLinkId: photoLinkId,
    photoLinkVersion: photoLinkVersion,
    sessionId: sessionId,
    waterbodyId: waterbodyId,
    phase: phase,
    operationId: operationId ?? this.operationId,
    errorCode: errorCode,
    result: result,
    casting: casting,
  );
  Map<String, Object?> toJson() => {
    'media_id': mediaId,
    'source_sha256': sourceSha256,
    'local_sha256': localSha256,
    'language': language,
    'photo_link_id': photoLinkId,
    'photo_link_version': photoLinkVersion,
    'session_id': sessionId,
    'waterbody_id': waterbodyId,
    'phase': phase,
    'operation_id': operationId,
    'error_code': errorCode,
    'result': result,
    if (casting != null) 'casting': casting!.toJson(),
  };
}
