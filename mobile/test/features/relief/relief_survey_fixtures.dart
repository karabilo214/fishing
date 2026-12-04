import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fishtactix/features/relief/domain/relief_snapshot.dart';

import 'relief_fixtures.dart';

const body = 'abcdef00-0000-4000-8000-000000000001';
const dataset = 'syke-depth-areas';
const rootPath = '/waterbodies/$body/relief/$dataset';

Map<String, Object?> survey(String reference) => {
  'key': sha256
      .convert(utf8.encode(jsonEncode([body, dataset, 'L1', reference])))
      .toString(),
  'kind': 'survey',
  'lake_ref': 'L1',
  'survey_ref': reference,
  'zone_count': 2,
  'within_zone_budget': true,
};

Map<String, Object?> part(Map<String, Object?> scope) {
  final data = reliefResponse(body, dataset);
  final artifact = data['artifact']! as Map<String, Object?>;
  artifact['schema_version'] = 'measured-relief-artifact/v3';
  artifact['topology_version'] = 'measured-relief-topology/v2';
  artifact['scope'] = scope;
  final collection = artifact['feature_collection']! as Map<String, Object?>;
  final feature =
      (collection['features']! as List<Object?>).single!
          as Map<String, Object?>;
  final properties = feature['properties']! as Map<String, Object?>;
  (properties['provenance']! as Map<String, Object?>)['scope'] = scope;
  final second = jsonDecode(jsonEncode(feature)) as Map<String, Object?>;
  second['id'] = 'd' * 64;
  collection['features'] = [feature, second];
  return {
    ...data,
    'schema_version': 'measured-relief-snapshot/v2',
    'scope_key': scope['key'],
    'scope': scope,
  };
}

Map<String, Object?> root(List<Map<String, Object?>> scopes) {
  final data = reliefResponse(body, dataset);
  final artifact = data['artifact']! as Map<String, Object?>;
  artifact['status'] = 'scope_too_large';
  artifact['feature_collection'] = {
    'type': 'FeatureCollection',
    'features': <Object?>[],
  };
  return {...data, 'available_scopes': scopes};
}

ReliefSnapshot snapshot(Map<String, Object?> data) => ReliefSnapshot.fromJson(
  data,
  waterbodyId: body,
  datasetId: dataset,
  checkedAt: DateTime.utc(2026, 12, 4),
  scopeKey: data['scope_key'] as String? ?? 'waterbody',
);
