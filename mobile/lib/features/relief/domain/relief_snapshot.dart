import 'dart:convert';

import 'package:crypto/crypto.dart';

class ReliefSnapshot {
  const new _(
    this.waterbodyId,
    this.datasetId,
    this.status,
    this.builtAt,
    this.revision,
    this.artifact,
    this.checkedAt,
    this.scopeKey,
    this.availableScopes,
  );

  factory fromJson(
    Map<String, Object?> data, {
    required String waterbodyId,
    required String datasetId,
    required DateTime checkedAt,
    String scopeKey = 'waterbody',
  }) {
    final scoped = scopeKey != 'waterbody';
    if (data['schema_version'] !=
            (scoped
                ? 'measured-relief-snapshot/v2'
                : 'measured-relief-snapshot/v1') ||
        (data['scope_key'] ?? 'waterbody') != scopeKey ||
        data['waterbody_id'] != waterbodyId ||
        data['dataset_id'] != datasetId ||
        data['not_for_navigation'] != true ||
        !states.contains(data['status'])) {
      throw const FormatException('Invalid relief snapshot scope or version');
    }
    final status = data['status']! as String;
    ReliefScope? scope;
    if (data['scope'] != null) {
      scope = ReliefScope.fromJson(_map(data['scope']), waterbodyId, datasetId);
      if (!scoped || scope.key != scopeKey) {
        throw const FormatException('Invalid survey binding');
      }
    }
    if (scoped && status == 'current' && scope == null) {
      throw const FormatException('Missing survey binding');
    }
    final available = data['available_scopes'] ?? const <Object?>[];
    if (available is! List<Object?> ||
        available.length > 49 ||
        scoped && available.isNotEmpty) {
      throw const FormatException('Invalid relief scope list');
    }
    final scopes = <ReliefScope>[];
    final scopeIds = <String>{};
    for (final raw in available) {
      final item = ReliefScope.fromJson(_map(raw), waterbodyId, datasetId);
      if (!scopeIds.add(item.key)) {
        throw const FormatException('Duplicate survey');
      }
      scopes.add(item);
    }
    final built = data['built_at'];
    if (built != null && built is! String) {
      throw const FormatException('Invalid relief build time');
    }
    final builtAt = built == null ? null : DateTime.tryParse(built as String);
    if (built != null && builtAt == null) {
      throw const FormatException('Invalid relief build time');
    }
    final revision = data['revision'];
    if (revision != null &&
        (revision is! String || !_hash.hasMatch(revision))) {
      throw const FormatException('Invalid relief revision');
    }
    Map<String, Object?>? artifact;
    if (status == 'current') {
      artifact = _map(data['artifact']);
      final version = artifact['schema_version'];
      final topology = artifact['topology_version'];
      final supported =
          version == 'measured-relief-artifact/v1' &&
              !scoped &&
              topology == 'measured-relief-topology/v1' ||
          (version == 'measured-relief-artifact/v2' && !scoped ||
                  version == 'measured-relief-artifact/v3' && scoped) &&
              topology == 'measured-relief-topology/v2';
      if (builtAt == null ||
          revision == null ||
          !supported ||
          artifact['waterbody_id'] != waterbodyId ||
          artifact['dataset_id'] != datasetId ||
          artifact['revision'] != revision ||
          (scoped && !scope!.matches(artifact['scope'])) ||
          artifact['not_for_navigation'] != true ||
          artifact['source_sha256'] is! String ||
          !_hash.hasMatch(artifact['source_sha256']! as String) ||
          artifact['licence'] is! String ||
          artifact['attribution'] is! String ||
          artifact['water_level_adjustment'] != 'not_applied' ||
          !{
            'available',
            'insufficient_data',
            'scope_too_large',
          }.contains(artifact['status'])) {
        throw const FormatException('Invalid relief artifact');
      }
      final collection = _map(artifact['feature_collection']);
      if (collection['type'] != 'FeatureCollection' ||
          collection['features'] is! List<Object?>) {
        throw const FormatException('Invalid relief collection');
      }
      final ids = <String>{};
      for (final raw in collection['features']! as List<Object?>) {
        final feature = _map(raw);
        final id = feature['id'];
        final properties = _map(feature['properties']);
        final provenance = _map(properties['provenance']);
        final kind = properties['kind'];
        final classCandidate =
            {
              'measured-relief-artifact/v2',
              'measured-relief-artifact/v3',
            }.contains(version) &&
            {
              'local_deeper_class_candidate',
              'local_shallower_class_candidate',
            }.contains(kind);
        if (classCandidate &&
            (properties['basis'] != 'interval_class_order' ||
                properties['minimum_relief_m'] != 0)) {
          throw const FormatException('Invalid depth class evidence');
        }
        if (feature['type'] != 'Feature' ||
            id is! String ||
            !_hash.hasMatch(id) ||
            !ids.add(id) ||
            !(classCandidate ||
                {
                  'depth_class_boundary',
                  'local_depression_candidate',
                  'local_rise_candidate',
                }.contains(kind)) ||
            provenance['waterbody_id'] != waterbodyId ||
            provenance['dataset_id'] != datasetId ||
            (scoped && !scope!.matches(provenance['scope'])) ||
            provenance['source_sha256'] != artifact['source_sha256'] ||
            provenance['not_for_navigation'] != true ||
            provenance['water_level_adjustment'] != 'not_applied') {
          throw const FormatException('Invalid relief feature');
        }
        if (kind == 'depth_class_boundary') {
          _range(properties['min_m'], properties['max_m']);
          final lo = properties['min_m']! as num;
          final hi = properties['max_m']! as num;
          final direction = lo > 0
              ? 'deeper'
              : (hi < 0 ? 'shallower' : 'undetermined');
          if (properties['direction'] != direction) {
            throw const FormatException('Invalid relief direction');
          }
        } else {
          final interval = _map(properties['depth_interval']);
          if (properties['zone'] is! String ||
              properties['zone'] != interval['id']) {
            throw const FormatException('Unbound relief depth interval');
          }
          _range(
            interval['depth_min_m'],
            interval['depth_max_m'],
            nonnegative: true,
          );
        }
        _geometry(
          _map(feature['geometry']),
          boundary: kind == 'depth_class_boundary',
        );
      }
      if (artifact['status'] != 'available' && ids.isNotEmpty) {
        throw const FormatException('Geometry without sufficient relief data');
      }
    } else if (data['artifact'] != null) {
      throw const FormatException('Geometry in an unavailable relief snapshot');
    }
    return ReliefSnapshot._(
      waterbodyId,
      datasetId,
      status,
      builtAt?.toUtc(),
      revision as String?,
      artifact,
      checkedAt.toUtc(),
      scopeKey,
      List.unmodifiable(scopes),
    );
  }

  final String waterbodyId;
  final String datasetId;
  final String scopeKey;
  final List<ReliefScope> availableScopes;

  /// Last server check, not a guarantee of current survey or water level.
  final String status;
  final DateTime? builtAt;
  final String? revision;
  final Map<String, Object?>? artifact;
  final DateTime checkedAt;

  static final _hash = RegExp(r'^[a-f0-9]{64}$');
  static const states = {
    'current',
    'not_built',
    'stale',
    'provider_disabled',
    'unsupported_source',
    'unavailable',
    'delivery_too_large',
  };

  static Map<String, Object?> _map(Object? value) {
    if (value is! Map<String, Object?>) {
      throw const FormatException('Invalid relief object');
    }
    return value;
  }

  static void _range(Object? min, Object? max, {bool nonnegative = false}) {
    if (min is! num ||
        max is! num ||
        !min.isFinite ||
        !max.isFinite ||
        min > max ||
        nonnegative && min < 0) {
      throw const FormatException('Invalid relief interval');
    }
  }

  static void _geometry(
    Map<String, Object?> geometry, {
    required bool boundary,
  }) {
    final type = geometry['type'];
    final coordinates = geometry['coordinates'];
    if (coordinates is! List<Object?> || coordinates.isEmpty) {
      throw const FormatException('Empty relief geometry');
    }
    if (boundary && type == 'LineString') {
      _line(coordinates);
    } else if (boundary && type == 'MultiLineString') {
      for (final line in coordinates) {
        if (line is! List<Object?>) throw const FormatException('Invalid line');
        _line(line);
      }
    } else if (!boundary && type == 'MultiPolygon') {
      for (final polygon in coordinates) {
        if (polygon is! List<Object?> || polygon.isEmpty) {
          throw const FormatException('Invalid polygon');
        }
        for (final ring in polygon) {
          if (ring is! List<Object?> || ring.length < 4) {
            throw const FormatException('Invalid polygon ring');
          }
          _line(ring);
          final first = ring.first! as List<Object?>;
          final last = ring.last! as List<Object?>;
          if (first[0] != last[0] || first[1] != last[1]) {
            throw const FormatException('Open polygon ring');
          }
        }
      }
    } else {
      throw const FormatException('Incompatible relief geometry');
    }
  }

  static void _line(List<Object?> line) {
    if (line.length < 2) throw const FormatException('Short relief line');
    for (final point in line) {
      if (point is! List<Object?> ||
          point.length != 2 ||
          point[0] is! num ||
          point[1] is! num) {
        throw const FormatException('Invalid relief position');
      }
      final lon = (point[0]! as num).toDouble();
      final lat = (point[1]! as num).toDouble();
      if (!lon.isFinite ||
          !lat.isFinite ||
          lon < -180 ||
          lon > 180 ||
          lat < -90 ||
          lat > 90) {
        throw const FormatException('Invalid relief coordinates');
      }
    }
  }
}

class ReliefScope {
  const new _(
    this.key,
    this.lakeRef,
    this.surveyRef,
    this.zoneCount,
    this.withinBudget,
  );
  factory fromJson(Map<String, Object?> data, String body, String dataset) {
    final key = data['key'];
    final lake = data['lake_ref'];
    final survey = data['survey_ref'];
    final count = data['zone_count'];
    final budget = data['within_zone_budget'];
    if (key is! String ||
        lake is! String ||
        survey is! String ||
        count is! int ||
        count < 1 ||
        budget is! bool ||
        budget != (count <= 2000) ||
        data['kind'] != 'survey' ||
        key !=
            sha256
                .convert(utf8.encode(_phpJson([body, dataset, lake, survey])))
                .toString()) {
      throw const FormatException('Invalid relief survey');
    }
    return ReliefScope._(key, lake, survey, count, budget);
  }
  static String _phpJson(List<String> values) {
    final out = StringBuffer();
    for (final unit in jsonEncode(values).codeUnits) {
      if (unit == 47) {
        out.write(r'\/');
      } else if (unit > 127) {
        out.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
      } else {
        out.writeCharCode(unit);
      }
    }
    return out.toString();
  }

  final String key;
  final String lakeRef;
  final String surveyRef;
  final int zoneCount;
  final bool withinBudget;
  bool matches(Object? value) =>
      value is Map<String, Object?> &&
      value['key'] == key &&
      value['kind'] == 'survey' &&
      value['lake_ref'] == lakeRef &&
      value['survey_ref'] == surveyRef &&
      value['zone_count'] == zoneCount &&
      value['within_zone_budget'] == withinBudget;
}
