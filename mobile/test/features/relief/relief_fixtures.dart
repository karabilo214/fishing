import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

Map<String, Object?> reliefResponse(
  String body,
  String dataset, {
  String status = 'current',
}) {
  final provenance = <String, Object?>{
    'waterbody_id': body,
    'dataset_id': dataset,
    'source_sha256': 'b' * 64,
    'not_for_navigation': true,
    'water_level_adjustment': 'not_applied',
  };
  return {
    'schema_version': 'measured-relief-snapshot/v1',
    'waterbody_id': body,
    'dataset_id': dataset,
    'status': status,
    'not_for_navigation': true,
    'built_at': '2026-12-04T12:00:00Z',
    'revision': 'a' * 64,
    'artifact': status != 'current'
        ? null
        : {
            ...provenance,
            'schema_version': 'measured-relief-artifact/v1',
            'topology_version': 'measured-relief-topology/v1',
            'revision': 'a' * 64,
            'status': 'available',
            'licence': 'Synthetic',
            'attribution': 'Synthetic',
            'feature_collection': {
              'type': 'FeatureCollection',
              'features': [
                {
                  'type': 'Feature',
                  'id': 'c' * 64,
                  'geometry': {
                    'type': 'LineString',
                    'coordinates': [
                      [24.0, 61.0],
                      [24.01, 61.0],
                    ],
                  },
                  'properties': {
                    'kind': 'depth_class_boundary',
                    'from': 'source:a',
                    'to': 'source:b',
                    'min_m': 3.0,
                    'max_m': 6.0,
                    'direction': 'deeper',
                    'provenance': provenance,
                  },
                },
              ],
            },
          },
  };
}

Map<String, Object?> reliefDepthContext(
  String body,
  List<String> datasets, {
  String mode = 'A',
}) => {
  'waterbody_id': body,
  'not_for_navigation': true,
  'mode': mode,
  'datasets': [
    for (final id in datasets) {'id': id},
  ],
  'zones': {
    'type': 'FeatureCollection',
    'features': [
      for (final id in datasets)
        {
          'type': 'Feature',
          'properties': {'dataset': id},
        },
    ],
  },
};

ResponseBody delayedRelief(
  Completer<void> reply,
  Object data, {
  int status = 200,
}) => ResponseBody(
  Stream<Uint8List>.fromFuture(
    reply.future.then((_) => Uint8List.fromList(utf8.encode(jsonEncode(data)))),
  ),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

Map<String, Object?> reliefPage(
  Map<String, Object?> snapshot, {
  int offset = 0,
  int? nextOffset,
  int? total,
  List<Object?>? features,
}) {
  final artifact = snapshot['artifact'] as Map<String, Object?>?;
  final collection = artifact?['feature_collection'] as Map<String, Object?>?;
  final all = collection?['features'] as List<Object?>? ?? <Object?>[];
  final manifest = artifact == null
      ? null
      : (Map<String, Object?>.of(artifact)
          ..remove('feature_collection')
          ..remove('revision')
          ..remove('scope'));
  return {
    'schema_version': 'measured-relief-page/v1',
    'waterbody_id': snapshot['waterbody_id'],
    'dataset_id': snapshot['dataset_id'],
    'scope_key': snapshot['scope_key'] ?? 'waterbody',
    'scope': snapshot['scope'],
    'not_for_navigation': true,
    'status': snapshot['status'],
    'built_at': snapshot['built_at'],
    'revision': snapshot['revision'],
    'offset': offset,
    'next_offset': nextOffset,
    'total_features': total ?? all.length,
    'manifest': manifest,
    'features': features ?? all,
  };
}
