import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/photo_analysis/domain/casting_photo_input.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation_feedback.dart'
    show feedbackIds;
import 'package:fishtactix/features/weather/domain/weather_facts.dart';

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

typedef CastingAdviceText = ({String title, String detail});
typedef CastingDepthRange = ({double minM, double? maxM});

class CastingPointTactics {
  const new({
    required this.tackle,
    required this.retrieve,
    required this.depths,
    this.depthRange,
    this.framePoint,
  });

  final CastingAdviceText tackle;
  final CastingAdviceText retrieve;
  final CastingAdviceText depths;
  final CastingDepthRange? depthRange;
  final FramePoint? framePoint;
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
    this.prioritizedZones = const [],
    this.framePriorities = const {},
    this.castingReasons = const {},
    this.frameReasons = const {},
    this.castingTactics = const {},
    this.frameTactics = const {},
  });
  factory fromJson(
    Map<String, Object?> result, {
    required String? mediaId,
    required String? sourceSha256,
    CastingPhotoInput? casting,
    List<PhotoDepthBand> depthBands = const [],
  }) {
    final raw = result['analysis'];
    final version = raw is Map<String, Object?> ? raw['schema_version'] : null;
    final supportsTactics = version == 'ai-place-photo-analysis-output/v5';
    final supportsReasons =
        supportsTactics || version == 'ai-place-photo-analysis-output/v4';
    final supportsPriorities =
        supportsReasons || version == 'ai-place-photo-analysis-output/v3';
    final castingVersion =
        supportsPriorities || version == 'ai-place-photo-analysis-output/v2';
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
      if (supportsPriorities) ...['casting_priorities', 'frame_priorities'],
    ]);
    CastingPhotoZone readZone(Object? value) {
      final id = value is String
          ? RegExp(r'^zone_([1-9][0-9]?)$').firstMatch(value)
          : null;
      final index = id == null ? null : int.parse(id[1]!) - 1;
      final zone = casting?.selected(index);
      if (zone == null || raw['status'] == 'unavailable') {
        throw const FormatException('Invalid casting zone selection.');
      }
      return zone;
    }

    final chosen = raw['selected_casting_candidate'];
    final selectedZone = chosen == null ? null : readZone(chosen);
    final prioritizedZones =
        <({CastingPhotoZone zone, CastingPriority priority})>[];
    final castingReasons = <CastingPhotoZone, String>{};
    final castingTactics = <CastingPhotoZone, CastingPointTactics>{};

    CastingPointTactics readTactics(
      Object? value, {
      CastingPhotoZone? zone,
      FramePoint? framePoint,
    }) {
      if (value is! Map<String, Object?>) {
        throw const FormatException('Invalid point tactics.');
      }
      keys(value, ['tackle', 'retrieve', 'depths']);
      CastingAdviceText card(Object? raw, {bool depth = false}) {
        if (raw is! Map<String, Object?>) {
          throw const FormatException('Invalid point tactics card.');
        }
        keys(raw, ['title', 'detail', if (depth) 'band_from_m']);
        return (
          title: text(raw['title'], 80),
          detail: text(raw['detail'], 240),
        );
      }

      final depths = card(value['depths'], depth: true);
      final start = (value['depths']! as Map<String, Object?>)['band_from_m'];
      final band = depthBands.where((item) => item.fromM == start).firstOrNull;
      if (start != null && (start is! int || zone != null || band == null)) {
        throw const FormatException('Invalid point depth band.');
      }
      final range = zone != null
          ? (minM: zone.depthMinM, maxM: zone.depthMaxM)
          : band == null
          ? null
          : (minM: band.minM, maxM: band.maxM);
      return CastingPointTactics(
        tackle: card(value['tackle']),
        retrieve: card(value['retrieve']),
        depths: depths,
        depthRange: range,
        framePoint: framePoint,
      );
    }

    if (supportsPriorities) {
      final grades = raw['casting_priorities'];
      if (grades is! List<Object?> || grades.length > 16) {
        throw const FormatException('Invalid casting priorities.');
      }
      final seen = <Object?>{};
      for (final grade in grades) {
        if (grade is! Map<String, Object?>) {
          throw const FormatException('Invalid casting priority.');
        }
        keys(grade, [
          'id',
          'priority',
          if (supportsReasons) 'reason',
          if (supportsTactics) 'tactics',
        ]);
        final zone = readZone(grade['id']);
        final priority = CastingPriority.values
            .where((value) => value.name == grade['priority'])
            .firstOrNull;
        if (!seen.add(grade['id']) ||
            priority == null ||
            (grade['id'] == chosen && priority != CastingPriority.high)) {
          throw const FormatException('Invalid casting priority.');
        }
        prioritizedZones.add((zone: zone, priority: priority));
        if (supportsReasons) castingReasons[zone] = text(grade['reason'], 220);
        if (supportsTactics) {
          castingTactics[zone] = readTactics(grade['tactics'], zone: zone);
        }
      }
      if (chosen != null && !seen.contains(chosen)) {
        throw const FormatException('Missing selected casting priority.');
      }
      prioritizedZones.sort(
        (a, b) => a.priority.index.compareTo(b.priority.index),
      );
    } else if (selectedZone != null) {
      prioritizedZones.add((
        zone: selectedZone,
        priority: CastingPriority.high,
      ));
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
    final framePriorities = <String, CastingPriority>{};
    final frameReasons = <String, String>{};
    final frameTactics = <String, CastingPointTactics>{};
    if (supportsPriorities) {
      final grades = raw['frame_priorities'];
      if (grades is! List<Object?> ||
          grades.length > 9 ||
          (grades.isNotEmpty &&
              (casting != null || raw['status'] == 'unavailable'))) {
        throw const FormatException('Invalid frame priorities.');
      }
      final observed = parsed
          .where((finding) => finding.kind == 'observation')
          .expand((finding) => finding.cells)
          .toSet();
      for (final grade in grades) {
        if (grade is! Map<String, Object?>) {
          throw const FormatException('Invalid frame priority.');
        }
        keys(grade, [
          'cell',
          'priority',
          if (supportsReasons) 'reason',
          if (supportsTactics) ...['point', 'tactics'],
        ]);
        final cell = grade['cell'];
        final priority = CastingPriority.values
            .where((value) => value.name == grade['priority'])
            .firstOrNull;
        if (cell is! String ||
            !RegExp(r'^[ABC][123]$').hasMatch(cell) ||
            !supportsTactics && !observed.contains(cell) ||
            framePriorities.containsKey(cell) ||
            priority == null) {
          throw const FormatException('Invalid frame priority.');
        }
        framePriorities[cell] = priority;
        if (supportsReasons) frameReasons[cell] = text(grade['reason'], 220);
        if (supportsTactics) {
          final point = grade['point'];
          if (point is! Map<String, Object?>) {
            throw const FormatException('Invalid casting point.');
          }
          keys(point, ['x', 'y']);
          final x = point['x'];
          final y = point['y'];
          if (x is! num ||
              y is! num ||
              !x.isFinite ||
              !y.isFinite ||
              x < .02 ||
              x > .98 ||
              y < .02 ||
              y > .98 ||
              (x * 3).floor() != cell.codeUnitAt(0) - 'A'.codeUnitAt(0) ||
              (y * 3).floor() != cell.codeUnitAt(1) - '1'.codeUnitAt(0)) {
            throw const FormatException(
              'Casting point outside its frame cell.',
            );
          }
          frameTactics[cell] = readTactics(
            grade['tactics'],
            framePoint: (x: x.toDouble(), y: y.toDouble()),
          );
        }
      }
    }
    final parsedAdvice =
        <
          ({
            String title,
            String reason,
            List<String> warnings,
            List<String> tackleIds,
          })
        >[];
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
        tackleIds: strings(item['tackle_ids']),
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
      prioritizedZones: List.unmodifiable(prioritizedZones),
      framePriorities: Map.unmodifiable(framePriorities),
      castingReasons: Map.unmodifiable(castingReasons),
      frameReasons: Map.unmodifiable(frameReasons),
      castingTactics: Map.unmodifiable(castingTactics),
      frameTactics: Map.unmodifiable(frameTactics),
    );
  }

  final List<String?> feedbackTargets;
  final CastingPhotoZone? selectedZone;
  final List<({CastingPhotoZone zone, CastingPriority priority})>
  prioritizedZones;
  final Map<String, CastingPriority> framePriorities;
  final Map<CastingPhotoZone, String> castingReasons;
  final Map<String, String> frameReasons;
  final Map<CastingPhotoZone, CastingPointTactics> castingTactics;
  final Map<String, CastingPointTactics> frameTactics;
  final List<PlacePhotoFinding> findings;
  final List<
    ({
      String title,
      String reason,
      List<String> warnings,
      List<String> tackleIds,
    })
  >
  advice;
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

class PhotoActivityIndex {
  const new(
    this.species,
    this.index, {
    required this.regional,
    this.physiology = const {},
  });

  factory fromJson(Map<String, Object?> json) {
    final species = json['species'];
    final index = json['index'];
    final regional = json['regional'];
    if (species is! String ||
        CastingPhotoInput.validTarget(species) != species ||
        index is! num ||
        !index.isFinite ||
        index < 0 ||
        index > 100 ||
        regional is! bool) {
      throw const FormatException('Invalid photo activity index.');
    }
    return PhotoActivityIndex(
      species,
      index.toDouble(),
      regional: regional,
      physiology: {
        for (final entry
            in (json['physiology'] as Map<String, Object?>? ?? const {})
                .entries)
          entry.key: (entry.value! as num).toDouble(),
      },
    );
  }

  final String species;
  final double index;
  final bool regional;
  final Map<String, double> physiology;

  Map<String, Object?> toJson() => {
    'species': species,
    'index': index,
    'regional': regional,
    if (physiology.isNotEmpty) 'physiology': physiology,
  };
}

class PhotoDepthBand {
  const new({
    required this.fromM,
    required this.toM,
    required this.minM,
    required this.maxM,
    required this.cells,
  });

  factory fromJson(Map<String, Object?> json) => PhotoDepthBand(
    fromM: json['from_m']! as int,
    toM: json['to_m']! as int,
    minM: (json['min_m']! as num).toDouble(),
    maxM: (json['max_m'] as num?)?.toDouble(),
    cells: json['cells']! as int,
  );
  final int fromM;
  final int toM;
  final double minM;
  final double? maxM;
  final int cells;

  Map<String, Object?> toJson() => {
    'from_m': fromM,
    'to_m': toM,
    'min_m': minM,
    'max_m': maxM,
    'cells': cells,
  };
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
    this.frameWaterPoints,
    this.activity = const [],
    this.includePriorities = false,
    this.includePointReasons = false,
    this.includePointTactics = false,
    this.liveSession = false,
    this.depthBands = const [],
    this.forecastPoint,
    this.targetSpecies,
  });
  factory fromJson(String id, String owner, Map<String, Object?> data) {
    final uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
    for (final value in [id, owner, data['session_id']]) {
      if (value is! String || !uuid.hasMatch(value)) {
        throw const FormatException('Invalid saved analysis identity.');
      }
    }
    final hasPhoto = data['media_id'] != null;
    if (hasPhoto) {
      for (final value in [data['media_id'], data['photo_link_id']]) {
        if (value is! String || !uuid.hasMatch(value)) {
          throw const FormatException('Invalid saved photo identity.');
        }
      }
      for (final value in [data['source_sha256'], data['local_sha256']]) {
        if (value is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(value)) {
          throw const FormatException('Invalid saved analysis source.');
        }
      }
    } else if (data['live_session'] != true ||
        [
          data['photo_link_id'],
          data['source_sha256'],
          data['local_sha256'],
        ].any((value) => value != null)) {
      throw const FormatException('Invalid analysis without a photo.');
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
        (hasPhoto ? version is! int || version < 1 : version != null) ||
        (data['phase'] == 'succeeded') != (data['result'] != null) ||
        data['phase'] == 'succeeded' && operation == null) {
      throw const FormatException('Invalid saved analysis state.');
    }
    final value = SavedPlacePhotoAnalysis(
      id: id,
      owner: owner,
      mediaId: data['media_id'] as String?,
      sourceSha256: data['source_sha256'] as String?,
      localSha256: data['local_sha256'] as String?,
      language: data['language']! as String,
      phase: data['phase']! as String,
      photoLinkId: data['photo_link_id'] as String?,
      photoLinkVersion: version as int?,
      sessionId: data['session_id']! as String,
      waterbodyId: body as String?,
      operationId: operation as String?,
      errorCode: data['error_code'] as String?,
      result: data['result'] as Map<String, Object?>?,
      includePriorities: data['include_priorities'] == true,
      includePointReasons: data['include_point_reasons'] == true,
      includePointTactics: data['include_point_tactics'] == true,
      targetSpecies: data['target_species'] as String?,
      liveSession: data['live_session'] == true,
      forecastPoint: switch (data['forecast_point']) {
        {'latitude': final num latitude, 'longitude': final num longitude} =>
          GridPoint.rounded(latitude.toDouble(), longitude.toDouble()),
        _ => null,
      },
      depthBands: [
        for (final band in data['depth_bands'] as List<Object?>? ?? const [])
          PhotoDepthBand.fromJson(band! as Map<String, Object?>),
      ],
      activity: [
        for (final entry in data['activity'] as List<Object?>? ?? const [])
          PhotoActivityIndex.fromJson(entry! as Map<String, Object?>),
      ],
      frameWaterPoints: _readFrameWaterPoints(data['frame_water_points']),
      casting: data['casting'] == null
          ? null
          : CastingPhotoInput.fromJson(
              data['casting']! as Map<String, Object?>,
            ),
    );
    if (value.result != null) value.answer;
    return value;
  }
  static List<FramePoint>? _readFrameWaterPoints(Object? value) {
    if (value == null) return null;
    if (value is! List<Object?> || value.length > 27) {
      throw const FormatException('Invalid frame water points.');
    }
    return [
      for (final point in value)
        if (point case [final num x, final num y]
            when x >= .02 && x <= .98 && y >= .02 && y <= .98)
          (x: x.toDouble(), y: y.toDouble())
        else
          throw const FormatException('Invalid frame water point.'),
    ];
  }

  final String id;
  final String owner;
  final String? mediaId;
  final String? sourceSha256;
  final String? localSha256;
  final String language;
  final String phase;
  final String? photoLinkId;
  final int? photoLinkVersion;
  final String sessionId;
  final String? waterbodyId;
  final String? operationId;
  final String? errorCode;
  final Map<String, Object?>? result;
  final CastingPhotoInput? casting;
  final List<FramePoint>? frameWaterPoints;
  final List<PhotoActivityIndex> activity;
  final bool includePriorities;
  final bool includePointReasons;
  final bool includePointTactics;
  final bool liveSession;
  final List<PhotoDepthBand> depthBands;
  final GridPoint? forecastPoint;
  final String? targetSpecies;
  bool get pending =>
      const ['waiting', 'uncertain', 'pending', 'running'].contains(phase);
  PlacePhotoAnswer? get answer => result == null
      ? null
      : PlacePhotoAnswer.fromJson(
          result!,
          mediaId: mediaId,
          sourceSha256: sourceSha256,
          casting: casting,
          depthBands: depthBands,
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
    frameWaterPoints: frameWaterPoints,
    activity: activity,
    includePriorities: includePriorities,
    includePointReasons: includePointReasons,
    includePointTactics: includePointTactics,
    liveSession: liveSession,
    depthBands: depthBands,
    forecastPoint: forecastPoint,
    targetSpecies: targetSpecies,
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
    if (frameWaterPoints case final points?)
      'frame_water_points': [
        for (final point in points) [point.x, point.y],
      ],
    if (includePriorities) 'include_priorities': true,
    if (includePointReasons) 'include_point_reasons': true,
    if (includePointTactics) 'include_point_tactics': true,
    if (targetSpecies != null) 'target_species': targetSpecies,
    if (liveSession) 'live_session': true,
    if (forecastPoint case final point?)
      'forecast_point': {
        'latitude': point.latitude,
        'longitude': point.longitude,
      },
    if (depthBands.isNotEmpty)
      'depth_bands': depthBands.map((band) => band.toJson()).toList(),
    if (activity.isNotEmpty)
      'activity': activity.map((entry) => entry.toJson()).toList(),
  };
}
